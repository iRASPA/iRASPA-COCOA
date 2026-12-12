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
import iRASPAKit
import RenderKit
import SymmetryKit
import SimulationKit
import LogViewKit
import MathKit
import PictureCreationService
import MovieCreationService
import BinaryCodable

class RenderTabViewController: NSTabViewController, NSMenuItemValidation, WindowControllerConsumer, ProjectConsumer, GlobalModifierFlagsConsumer
{
  weak var windowController: iRASPAWindowController?
  
  weak var renderDataSource: RKRenderDataSource?
  
  let ancherDistance: CGFloat = 8
  @IBOutlet var transformationPanel: NSTabView?
  var transformationPanelLeftLayoutConstraint : NSLayoutConstraint?
  
  // the sequence strip of a protein or DNA along the bottom of the view (SequenceStripView.swift)
  var sequenceStripPanel: SequenceStripPanel? = nil
  weak var sequenceStripStructure: Structure? = nil
  var sequenceStripSelection: Set<SKAtomTreeNode> = []
  var sequenceStripTilingCache: SequenceStripTilingCache? = nil
  var transformationPanelTopLayoutConstraint : NSLayoutConstraint?
  private var transformationPanelVisibilityGeneration: UInt = 0

  
  enum Tracking {
    case none                          // initialized value
    case addToSelection                // command-key
    case newSelection                  // shift-key
    case measurement                   // option-key
    case translateSelection            // option and command-key
    case mouseClickWithoutKeyModifiers // mouse-click with modifiers key
    
    case draggedAddToSelection      // drag + command
    case draggedNewSelection        // drag + shift
    case draggedWithoutKeyModifiers // drag
  }
  
  var tracking: Tracking = .none
  var startPoint: NSPoint? = NSPoint()
  var pickedDepth: Float? = 1.0
  /// When true, ribbon picks select the secondary-structure segment instead of the residue (option-click / option-drag without command).
  var ribbonPickSelectsSegment: Bool = false
  
  public enum WindowAspectRatio: Int
  {
    case aspect_ratio_off = 0
    case aspect_ratio_4_to_3 = 1
    case aspect_ratio_16_to_9 = 2
    case aspect_ratio_1_to_1 = 3
    case aspect_ratio_1_85_to_1 = 4
    case aspect_ratio_2_39_to_1 = 5
    case aspect_ratio_21_to_9 = 6
    case aspect_ratio_3_to_2 = 7
    case aspect_ratio_3_to_1 = 8
  }
  
  var contextMenu: NSMenu? = nil
  var preferedRenderer: Int = 0
  var metalSupported: Bool = true
  
  var currentAspectRatio: WindowAspectRatio = WindowAspectRatio.aspect_ratio_off
  var currentAspectRatioValue: Double = 1.0
  
  

  var aspectRationConstraint_1_to_1: NSLayoutConstraint! = nil
  var aspectRationConstraint_4_to_3: NSLayoutConstraint! = nil
  var aspectRationConstraint_16_to_9: NSLayoutConstraint! = nil
  var aspectRationConstraint_1_85_to_1: NSLayoutConstraint! = nil
  var aspectRationConstraint_2_39_to_1: NSLayoutConstraint! = nil
  var aspectRationConstraint_21_9: NSLayoutConstraint! = nil
  var aspectRationConstraint_3_2: NSLayoutConstraint! = nil
  var aspectRationConstraint_3_1: NSLayoutConstraint! = nil
  
  
  
  // called when present in a NIB-file
  required init?(coder aDecoder: NSCoder)
  {
    super.init(coder: aDecoder)
    
    preferedRenderer = 0
    
    // Metal for OSX is available on 'El Capitan' 10.11 and beyond
    // Macs from 2012 onward should be compatible
    // Use the Metal-API to check whether the device is actually supported
      
    if let _: MTLDevice = MTLCreateSystemDefaultDevice()
    {
      preferedRenderer = 0
      metalSupported = true
    }
    else
    {
      fatalError("iRASPA requires METAL")
    }
  }
  
  var cameraBoundingBoxMenuItem: NSMenuItem? = nil
  var cameraAxesMenuItem: NSMenuItem? = nil
  
  
  // MARK: View lifecyle
  // =====================================================================
  
  // ViewDidLoad: bounds are not yet set (do not do geometry-related etup here)
  override func viewDidLoad()
  {
    super.viewDidLoad()
    
    // add viewMaxXMargin: necessary to avoid LAYOUT_CONSTRAINTS_NOT_SATISFIABLE during swiping
    self.view.autoresizingMask = [.height, .width, .maxXMargin]
   
    self.view.menu = NSMenu(title: "test")
    self.view.menu?.insertItem(withTitle: NSLocalizedString("Reset Camera Distance", comment: ""), action: #selector(resetCamera), keyEquivalent: "", at: 0)
    let cameraProjectionMenuItem = NSMenuItem(title: NSLocalizedString("Camera Projection", comment: ""), action: nil, keyEquivalent: "")
    
    let resetMenuItem = NSMenuItem(title: NSLocalizedString("Reset Camera To", comment: ""), action: nil, keyEquivalent: "")
    self.view.menu?.insertItem(resetMenuItem, at: 1)
    
    self.view.menu?.insertItem(cameraProjectionMenuItem, at: 2)
   
    cameraBoundingBoxMenuItem = NSMenuItem(title: NSLocalizedString("Show Bounding Box", comment: ""), action: #selector(toggleBoundingBox), keyEquivalent: "")
    cameraBoundingBoxMenuItem?.state = .off
    if let cameraBoundingBoxMenuItem = cameraBoundingBoxMenuItem
    {
      self.view.menu?.insertItem(cameraBoundingBoxMenuItem, at: 3)
    }
    
    self.view.menu?.insertItem(withTitle: NSLocalizedString("Compute AO High-Quality", comment: ""), action: #selector(computeHighQualityAmbientOcclusion), keyEquivalent: "", at: 4)
    
    let exportMenuItem = NSMenuItem(title: NSLocalizedString("Export To", comment: ""), action: nil, keyEquivalent: "")
    self.view.menu?.insertItem(exportMenuItem, at: 5)
    
    
    let projectionMenu: NSMenu = NSMenu(title: NSLocalizedString("Camera Projection", comment: ""))
    projectionMenu.insertItem(withTitle: NSLocalizedString("Orthographic", comment: ""), action: #selector(setCameraToOrthographic), keyEquivalent: "", at: 0)
    projectionMenu.insertItem(withTitle: NSLocalizedString("Perspective", comment: ""), action: #selector(setCameraToPerspective), keyEquivalent: "", at: 1)
    cameraProjectionMenuItem.submenu = projectionMenu
    
    let resetMenu: NSMenu = NSMenu(title: NSLocalizedString("Camera Reset To Direction", comment: ""))
    resetMenu.insertItem(withTitle: NSLocalizedString("Z-Direction", comment: ""), action: #selector(resetCameraToZ), keyEquivalent: "", at: 0)
    resetMenu.insertItem(withTitle: NSLocalizedString("Y-Direction", comment: ""), action: #selector(resetCameraToY), keyEquivalent: "", at: 1)
    resetMenu.insertItem(withTitle: NSLocalizedString("X-Direction", comment: ""), action: #selector(resetCameraToX), keyEquivalent: "", at: 2)
    resetMenuItem.submenu = resetMenu
    
    let exportMenu: NSMenu = NSMenu(title: NSLocalizedString("Export To", comment: ""))
    exportMenu.insertItem(withTitle: NSLocalizedString("PDB", comment: ""), action: #selector(exportToPDB), keyEquivalent: "", at: 0)
    exportMenu.insertItem(withTitle: NSLocalizedString("mmCIF", comment: ""), action: #selector(exportToMMCIF), keyEquivalent: "", at: 1)
    exportMenu.insertItem(withTitle: NSLocalizedString("CIF", comment: ""), action: #selector(exportToCIF), keyEquivalent: "", at: 2)
    exportMenu.insertItem(withTitle: NSLocalizedString("XYZ", comment: ""), action: #selector(exportToXYZ), keyEquivalent: "", at: 3)
    exportMenu.insertItem(withTitle: NSLocalizedString("VASP POSCAR", comment: ""), action: #selector(exportToVASP), keyEquivalent: "", at: 4)
    exportMenuItem.submenu = exportMenu
    
    let sequenceStripMenuItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show Sequence Strip", comment: ""), action: #selector(toggleSequenceStrip(_:)), keyEquivalent: "")
    sequenceStripMenuItem.target = self
    self.view.menu?.addItem(sequenceStripMenuItem)
    
    self.view.menu?.addItem(NSMenuItem.separator())
    let setColorMenuItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Color of Selected Atoms…", comment: ""), action: #selector(setColorOfSelectedAtoms(_:)), keyEquivalent: "")
    setColorMenuItem.target = self
    self.view.menu?.addItem(setColorMenuItem)
    let resetColorMenuItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset to Scheme Color", comment: ""), action: #selector(resetColorOfSelectedAtoms(_:)), keyEquivalent: "")
    resetColorMenuItem.target = self
    self.view.menu?.addItem(resetColorMenuItem)
    

    self.selectedTabViewItemIndex = preferedRenderer
    
    aspectRationConstraint_1_to_1 = NSLayoutConstraint(item: self.view, attribute: NSLayoutConstraint.Attribute.width, relatedBy: NSLayoutConstraint.Relation.equal, toItem: self.view, attribute: NSLayoutConstraint.Attribute.height, multiplier: 1.0, constant: 1.0)
    self.view.addConstraint(aspectRationConstraint_1_to_1)
    aspectRationConstraint_1_to_1.isActive = false
    
    aspectRationConstraint_4_to_3 = NSLayoutConstraint(item: self.view, attribute: NSLayoutConstraint.Attribute.width, relatedBy: NSLayoutConstraint.Relation.equal, toItem: self.view, attribute: NSLayoutConstraint.Attribute.height, multiplier: 4.0/3.0, constant: 1.0)
    self.view.addConstraint(aspectRationConstraint_4_to_3)
    aspectRationConstraint_4_to_3.isActive = false
    
    aspectRationConstraint_16_to_9 = NSLayoutConstraint(item: self.view, attribute: NSLayoutConstraint.Attribute.width, relatedBy: NSLayoutConstraint.Relation.equal, toItem: self.view, attribute: NSLayoutConstraint.Attribute.height, multiplier: 16.0/9.0, constant: 1.0)
    self.view.addConstraint(aspectRationConstraint_16_to_9)
    aspectRationConstraint_16_to_9.isActive = false
    
    aspectRationConstraint_1_85_to_1 = NSLayoutConstraint(item: self.view, attribute: NSLayoutConstraint.Attribute.width, relatedBy: NSLayoutConstraint.Relation.equal, toItem: self.view, attribute: NSLayoutConstraint.Attribute.height, multiplier: 1.85, constant: 1.0)
    self.view.addConstraint(aspectRationConstraint_1_85_to_1)
    aspectRationConstraint_1_85_to_1.isActive = false
    
    
    aspectRationConstraint_2_39_to_1 = NSLayoutConstraint(item: self.view, attribute: NSLayoutConstraint.Attribute.width, relatedBy: NSLayoutConstraint.Relation.equal, toItem: self.view, attribute: NSLayoutConstraint.Attribute.height, multiplier: 2.39, constant: 1.0)
    self.view.addConstraint(aspectRationConstraint_2_39_to_1)
    aspectRationConstraint_2_39_to_1.isActive = false
    
    aspectRationConstraint_21_9 = NSLayoutConstraint(item: self.view, attribute: NSLayoutConstraint.Attribute.width, relatedBy: NSLayoutConstraint.Relation.equal, toItem: self.view, attribute: NSLayoutConstraint.Attribute.height, multiplier: 21/9.0, constant: 1.0)
    self.view.addConstraint(aspectRationConstraint_21_9)
    aspectRationConstraint_21_9.isActive = false
    
    aspectRationConstraint_3_2 = NSLayoutConstraint(item: self.view, attribute: NSLayoutConstraint.Attribute.width, relatedBy: NSLayoutConstraint.Relation.equal, toItem: self.view, attribute: NSLayoutConstraint.Attribute.height, multiplier: 1.5, constant: 1.0)
    self.view.addConstraint(aspectRationConstraint_3_2)
    aspectRationConstraint_3_2.isActive = false
    
    aspectRationConstraint_3_1 = NSLayoutConstraint(item: self.view, attribute: NSLayoutConstraint.Attribute.width, relatedBy: NSLayoutConstraint.Relation.equal, toItem: self.view, attribute: NSLayoutConstraint.Attribute.height, multiplier: 3.0, constant: 1.0)
    self.view.addConstraint(aspectRationConstraint_3_1)
    aspectRationConstraint_3_1.isActive = false
  }
  
  // detect changes in the view-bounds, use these to update the 'Camera'-detail view (pictures and movies uses the aspect-ratio)
  override func viewDidLayout()
  {
    super.viewDidLayout()
    
    if let isKeyWindow = windowController?.window?.isKeyWindow, isKeyWindow
    {
      currentAspectRatioValue = Double(self.view.bounds.size.width/self.view.bounds.size.height)
      NotificationCenter.default.post(name: NSView.boundsDidChangeNotification, object: self)
    }
  }
  
  override func viewDidAppear()
  {
    super.viewDidAppear()
    
    if let view: RenderTabView = self.view as? RenderTabView
    {
      if view.trackingArea != nil
      {
        view.removeTrackingArea(view.trackingArea!)
      }
      let options : NSTrackingArea.Options = [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .enabledDuringMouseDrag  ]
      let trackingArea = NSTrackingArea(rect: view.bounds, options: options, owner: view, userInfo: nil)
      view.trackingArea = trackingArea
      view.addTrackingArea(trackingArea)
      
      if let transformationPanel = self.transformationPanel
      {
        transformationPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(transformationPanel)
        transformationPanelLeftLayoutConstraint = transformationPanel.leftAnchor.constraint(equalTo: view.leftAnchor, constant: ancherDistance)
        transformationPanelLeftLayoutConstraint?.isActive = true
        transformationPanelTopLayoutConstraint = transformationPanel.topAnchor.constraint(equalTo: view.topAnchor, constant: ancherDistance)
        transformationPanelTopLayoutConstraint?.isActive = true
        transformationPanel.isHidden = true
        transformationPanel.wantsLayer = true
        transformationPanel.layer?.opacity = 0.0
      }
      
      if proxyProject?.representedObject.loadedProjectStructureNode != nil
      {
        syncTransformationPanelToSelection(animated: false)
      }
      
      installSequenceStripIfNeeded()
    }
  }
  
  override func viewWillDisappear()
  {
    super.viewWillDisappear()
    
    if let view: RenderTabView = self.view as? RenderTabView
    {
      if view.trackingArea != nil
      {
        view.removeTrackingArea(view.trackingArea!)
      }
    }
    
    transformationPanelLeftLayoutConstraint?.isActive = false
    transformationPanelTopLayoutConstraint?.isActive = false
  }

  // MARK: protocol ProjectConsumer
  // =====================================================================
  
  weak var proxyProject: ProjectTreeNode?
  {
    didSet
    {
      self.representedObject = proxyProject?.representedObject.loadedProjectStructureNode
      reloadSequenceStrip()
      
      if let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode
      {
        self.renderDataSource = project
        
        syncTransformationPanelToSelection(animated: false)
        for tabViewItem in self.tabViewItems
        {
          if let renderViewController: RenderViewController = tabViewItem.viewController as? RenderViewController
          {
            renderViewController.renderDataSource = project
            renderViewController.renderCameraSource = project //proxyProject
          }
        }
        
        
        let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
        let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
        if let renderViewController: RenderViewController = tabViewItem.viewController as? RenderViewController
        {
          renderViewController.renderDataSource = project
          renderViewController.renderCameraSource = project //proxyProject
        }
      }
      else
      {
        renderViewController.renderDataSource = nil
        renderViewController.renderCameraSource = nil
        syncTransformationPanelToSelection(animated: false)
      }
    }
  }
  
 
  
  // MARK: Aspect ratio
  // =====================================================================
  
  var aspectRatioValue: Double
  {
    switch(currentAspectRatio)
    {
    case .aspect_ratio_off:
      return Double(self.view.bounds.size.width/self.view.bounds.size.height)
    case .aspect_ratio_4_to_3:
      return 4.0/3.0
    case .aspect_ratio_16_to_9:
      return 16.0/9.0
    case .aspect_ratio_1_to_1:
      return 1.0
    case .aspect_ratio_1_85_to_1:
      return 1.85 / 1.0
    case .aspect_ratio_2_39_to_1:
      return 2.39
    case .aspect_ratio_21_to_9:
      return 21.0/9.0
    case .aspect_ratio_3_to_2:
      return 1.5
    case .aspect_ratio_3_to_1:
      return 3.0
    }
  }

  
  func setfixedAspectRatio(ratio: WindowAspectRatio)
  {
    currentAspectRatio = ratio
    
    aspectRationConstraint_4_to_3.isActive = false
    aspectRationConstraint_16_to_9.isActive = false
    aspectRationConstraint_1_to_1.isActive = false
    aspectRationConstraint_1_85_to_1.isActive = false
    aspectRationConstraint_2_39_to_1.isActive = false
    aspectRationConstraint_21_9.isActive = false
    aspectRationConstraint_3_2.isActive = false
    aspectRationConstraint_3_1.isActive = false
    
    switch(ratio)
    {
    case .aspect_ratio_off:
      break
    case .aspect_ratio_4_to_3:
      aspectRationConstraint_4_to_3.isActive = true
    case .aspect_ratio_16_to_9:
      aspectRationConstraint_16_to_9.isActive = true
    case .aspect_ratio_1_to_1:
      aspectRationConstraint_1_to_1.isActive = true
    case .aspect_ratio_1_85_to_1:
      aspectRationConstraint_1_85_to_1.isActive = true
    case .aspect_ratio_2_39_to_1:
      aspectRationConstraint_2_39_to_1.isActive = true
    case .aspect_ratio_21_to_9:
      aspectRationConstraint_21_9.isActive = true
    case .aspect_ratio_3_to_2:
      aspectRationConstraint_3_2.isActive = true
    case .aspect_ratio_3_to_1:
      aspectRationConstraint_3_1.isActive = true
    }
  }

  // MARK: Printing
  // =====================================================================
  
  var printView: NSView?
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      return renderController.view
    }
    return nil
  }
  
  
  // MARK: Reloading
  // =====================================================================
    
  func redraw()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.redraw()
    }
  }
  
  @objc func reloadData()
  {
    reloadSequenceStrip()
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadData()
    }
  }
  
  func reloadVisibility()
  {
    reloadSequenceStrip()
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadVisibility()
    }
  }
  
  @objc func reloadLocalAxesSystem()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadLocalAxesSystem()
    }
  }
  
  @objc func reloadGlobalAxesSystem()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadGlobalAxesSystem()
    }
  }
  
  func reloadRenderData()
  {
    reloadSequenceStrip()
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadRenderData()
    }
  }
  
  func reloadBoundingBoxData()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadBoundingBoxData()
    }
  }

  func reloadPolyhedraData()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadPolyhedraData()
    }
  }
  
  func reloadRenderDataSelectedAtoms()
  {
    reloadSequenceStrip()
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadRenderDataSelectedAtoms()
    }
  }
  
  func reloadRenderDataSelectedInternalBonds()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadRenderDataSelectedAtoms()
    }
  }
  
  func reloadRenderDataSelectedPrimitives()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadRenderDataSelectedPrimitives()
    }
  }
  
  func updateLightUniforms()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.updateLightUniforms()
    }
  }
  
  func updateStructureUniforms()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.updateStructureUniforms()
    }
  }
  
  func updateIsosurfaceUniforms()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.updateIsosurfaceUniforms()
    }
  }
  
  func updateBlockingPocketUniforms()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.updateBlockingPocketUniforms()
    }
  }
  
  func updateIsosurface(completionHandler: @escaping () -> ())
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.updateAdsorptionSurface(completionHandler: completionHandler)
    }
  }
  
  func reloadBackgroundImage()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderController.reloadBackgroundImage()
    }
  }
  
  var renderViewController: RenderViewController
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    return tabViewItem.viewController as! RenderViewController
  }
  
  
  func invalidateIsosurface(cachedIsosurfaces: [RKRenderObject])
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderViewController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      if cachedIsosurfaces.isEmpty
      {
        renderViewController.invalidateIsosurfaces()
      }
      else
      {
        renderViewController.invalidateIsosurface(cachedIsosurfaces)
      }
    }
  }
  
  func invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [RKRenderObject])
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderViewController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      if cachedAmbientOcclusionTextures.isEmpty
      {
        renderViewController.invalidateCachedAmbientOcclusionTextures()
      }
      else
      {
        renderViewController.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures)
      }
    }
  }
  
  func updateAmbientOcclusion()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderViewController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderViewController.updateAmbientOcclusion()
    }
  }
    

  // MARK: Render quality
  // =====================================================================
  
  func setRenderQualityToMedium()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderViewController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderViewController.renderQuality = RKRenderQuality.medium
    }
  }
  
  func setRenderQualityToHigh()
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderViewController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      renderViewController.renderQuality = RKRenderQuality.high
    }
  }
  
  
  // MARK: Copy / Paste / Cut / Delete
  // =====================================================================
  
  @objc func copy(_ sender: AnyObject)
  {
    if let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode
    {
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      
      pasteboard.writeObjects(project.allObjects.compactMap({$0 as? AtomEditor}).flatMap{$0.readySelectedAtomsForCopyAndPaste()})
    }
  }
  
  @objc func paste(_ sender: AnyObject)
  {
    if let proxyProject: ProjectTreeNode = proxyProject,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode
    {
      if !proxyProject.isEditable
      {
        LogQueue.shared.warning(destination: windowController, message: "Paste unsuccesful: project is not editable.")
        return
      }
      
      if !proxyProject.isEnabled
      {
        LogQueue.shared.warning(destination: windowController, message: "Paste unsuccesful: project is temporary disabled.")
        return
      }
      
      
      var insertionData: [AtomAndBondsChangeDataStructure] = []
      let pasteboard = NSPasteboard.general
      
      if let atoms: [SKAtomTreeNode] = pasteboard.readObjects(forClasses: [SKAtomTreeNode.self], options: nil) as? [SKAtomTreeNode]
      {
        // TODO: paste into structures depending on the selected master-tab
        // For now: paste into all visible structures
        let objects: [Object] = project.allObjects.filter{$0.isVisible}
        for object in objects
        {
          if let atomViewer: AtomEditor = object as? AtomEditor
          {
            // create new sets of objects for each structure
            let objects: [SKAtomTreeNode] = atoms.copy()
            let asymmetricAtoms: [SKAsymmetricAtom] = objects.map{$0.representedObject}
            
            if let structure: Structure = object as? Structure
            {
              if let document: iRASPADocument = self.windowController?.currentDocument
              {
                structure.setRepresentationColorScheme(colorSets: document.colorSets, for: asymmetricAtoms)
                structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets, for: asymmetricAtoms)
              }
              structure.setRepresentationType(type: structure.atomRepresentationType, for: asymmetricAtoms)
              
              structure.setRepresentationStyle(style: structure.atomRepresentationStyle, for: asymmetricAtoms)
            
              structure.convertToNativePositions(newAtoms: objects)
              //let bonds: [SKBondNode] = structure.bonds(newAtoms: objects)
            }
            let bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = []
            
            let insertionIndex: Int = atomViewer.atomTreeController.rootNodes.count
            let data = AtomAndBondsChangeDataStructure(object: object, atoms: objects, indexPaths: Array(0..<objects.count).map{IndexPath(index: insertionIndex +   $0)}, selectedBonds: bonds, indexSet: IndexSet())
            insertionData.append(data)
          }
        }
        self.insertSelectedObjectsIn(insertedData:insertionData)
      }
    }
  }
  
  @objc func cut(_ sender: AnyObject)
  {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    
    if let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode
    {
      let nodes: [SKAtomTreeNode] = project.allObjects.compactMap({$0 as? Structure}).flatMap{$0.readySelectedAtomsForCopyAndPaste()}
      pasteboard.writeObjects(nodes)
    }
    self.deleteSelection()
  }
  
  // MARK: keyboard handling
  // =====================================================================
  
  
 
  
  public override func keyDown(with theEvent: NSEvent)
  {
    self.interpretKeyEvents([theEvent])
  }
  
  public override func moveWordLeft(_ sender: Any?)
  {
  }
  
  public override func moveWordRight(_ sender: Any?)
  {
  }
  
  public override func moveBackward(_ sender: Any?)
  {
  }
  
  public override func moveToBeginningOfParagraph(_ sender: Any?)
  {
    
  }
  
  public override func moveForward(_ sender: Any?)
  {
  }
  
  public override func moveToEndOfParagraph(_ sender: Any?)
  {
    
  }
  
  public override func deleteBackward(_ sender: Any?)
  {
    self.deleteSelection()
  }
  
  public override func deleteForward(_ sender: Any?)
  {
    self.deleteSelection()
  }
  
  public override func selectAll(_ sender: Any?)
  {
    if  let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      for object in project.allObjects
      {
        if object.isVisible
        {
          var bondSelection: IndexSet = []
          var previousBondSelection: IndexSet = []
          if let bondViewer: BondEditor = object as? BondEditor
          {
            bondSelection = IndexSet(IndexSet(integersIn: 0..<bondViewer.bondSetController.arrangedObjects.count).filter{bondViewer.bondSetController.arrangedObjects[$0].isVisible})
            previousBondSelection = bondViewer.bondSetController.selectedObjects
          }
          
          if let atomViewer: AtomViewer = object as? AtomViewer
          {
            self.setCurrentSelection(object: object, atomSelection: Set(atomViewer.atomTreeController.flattenedNodes().filter{$0.representedObject.isVisible}), previousAtomSelection: atomViewer.atomTreeController.selectedTreeNodes, bondSelection:  bondSelection, previousBondSelection: previousBondSelection)
          }
        }
      }
    }
  }
   
  
  func deleteSelection()
  {
    if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode,
       let proxyProject: ProjectTreeNode = proxyProject, proxyProject.isEnabled
    {
      
      var deleteData: [AtomAndBondsChangeDataStructure] = []
      for scene: Scene in project.sceneList.scenes
      {
        for movie in scene.movies
        {
          for object in movie.allObjects
          {
            if let atomViewer: AtomEditor = object as? AtomEditor
            {
              // get all selected atom tree nodes _and_ the children that are implicitly selected
              // sort the selected nodes accoording to the index-paths
              // the deepest nodes should be deleted first!
              let selectedAtoms: [SKAtomTreeNode] = atomViewer.atomTreeController.selectedTreeNodes.flatMap{$0.flattenedNodes()}.sorted(by: { $0.indexPath > $1.indexPath })
              let indexPaths: [IndexPath] = selectedAtoms.map{$0.indexPath}
              
              var indexSet: IndexSet = []
              var selectedBonds: [SKAsymmetricBond<SKAsymmetricAtom,SKAsymmetricAtom>] = []
              if let bondViewer: BondEditor = object as? BondEditor
              {
                indexSet = bondViewer.bondSetController.selectedObjects
                
                // add also all the bonds that are connected to a deleted atom
                let asymmetricAtoms: Set<SKAsymmetricAtom> = Set(selectedAtoms.map{$0.representedObject})
                for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
                {
                  if asymmetricAtoms.contains(bond.atom1) || asymmetricAtoms.contains(bond.atom2)
                  {
                    indexSet.insert(index)
                  }
                }
                selectedBonds = bondViewer.bondSetController.arrangedObjects[indexSet]
              }
              
              let data: AtomAndBondsChangeDataStructure = AtomAndBondsChangeDataStructure(object: object, atoms: selectedAtoms, indexPaths: indexPaths, selectedBonds:   selectedBonds, indexSet: indexSet)
              
              deleteData.append(data)
            }
          }
        }
      }
      if !deleteData.isEmpty
      {
        deleteSelectedObjectsFor(deletedData: deleteData)
      
        (self.view as? RenderTabView)?.evaluateSelectionAnimation()
      }
    }
  }
  
  // MARK: Transformation panel
  // =====================================================================
  
  func globalModifierFlagsChanged(_ flags: NSEvent.ModifierFlags)
  {
    if flags.contains(.option)
    {
      transformationPanel?.selectTabViewItem(at: 1)
    }
    else
    {
      transformationPanel?.selectTabViewItem(at: 0)
    }
  }
  
  func projectHasAtomSelection() -> Bool
  {
    guard let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode else { return false }
    return project.allObjects.compactMap({ $0 as? AtomViewer }).contains {
      !$0.atomTreeController.selectedTreeNodes.isEmpty || $0.atomTreeController.selectedTreeNode != nil
    }
  }
  
  func syncTransformationPanelToSelection(animated: Bool = true)
  {
    let hasSelection: Bool = projectHasAtomSelection()
    let isPanelVisible: Bool = !(transformationPanel?.isHidden ?? true)
    
    if hasSelection
    {
      if animated && !isPanelVisible
      {
        showTransformationPanel(oldSelectionEmpty: true, newSelectionEmpty: false)
      }
      else
      {
        showTransformationPanel(oldSelectionEmpty: false, newSelectionEmpty: false)
      }
    }
    else
    {
      if animated && isPanelVisible
      {
        showTransformationPanel(oldSelectionEmpty: false, newSelectionEmpty: true)
      }
      else
      {
        showTransformationPanel(oldSelectionEmpty: true, newSelectionEmpty: true)
      }
    }
  }
  
  func showTransformationPanel(oldSelectionEmpty: Bool, newSelectionEmpty: Bool)
  {
    switch(oldSelectionEmpty,newSelectionEmpty)
    {
    case (true,false):
      // show view
      transformationPanelVisibilityGeneration += 1
      self.transformationPanel?.isHidden = false
      self.transformationPanel?.layer?.opacity = 0.0
      self.transformationPanelLeftLayoutConstraint?.constant = -20
      NSAnimationContext.runAnimationGroup ({ [weak self] (context: NSAnimationContext) in
        context.timingFunction = CAMediaTimingFunction(name: .easeIn)
        context.duration = 0.25
        context.allowsImplicitAnimation = true
        self?.transformationPanelLeftLayoutConstraint?.animator().constant = self?.ancherDistance ?? 0
        self?.transformationPanel?.animator().layer?.opacity = 1.0
      }) {}
    case (false,true):
      // hide view
      transformationPanelVisibilityGeneration += 1
      let generation: UInt = transformationPanelVisibilityGeneration
      transformationPanelLeftLayoutConstraint?.constant = ancherDistance
      NSAnimationContext.runAnimationGroup ({ [weak self] (context: NSAnimationContext) in
        context.timingFunction = CAMediaTimingFunction(name: .easeIn)
        context.duration = 0.25
        context.allowsImplicitAnimation = true
        self?.transformationPanel?.animator().layer?.opacity = 0.0
        self?.transformationPanelLeftLayoutConstraint?.animator().constant = -20
        })
      { [weak self] in
        guard let self = self, generation == self.transformationPanelVisibilityGeneration else { return }
        if self.projectHasAtomSelection()
        {
          self.showTransformationPanel(oldSelectionEmpty: false, newSelectionEmpty: false)
        }
        else
        {
          self.transformationPanel?.isHidden = true
          self.transformationPanel?.layer?.opacity = 0.0
        }
      }
    case (true,true):
      // hide view
      transformationPanelVisibilityGeneration += 1
      self.transformationPanel?.isHidden = true
      self.transformationPanel?.layer?.opacity = 0.0
      self.transformationPanelLeftLayoutConstraint?.constant = -20
    case (false,false):
      // show view
      transformationPanelVisibilityGeneration += 1
      self.transformationPanel?.layer?.opacity = 1.0
      self.transformationPanel?.isHidden = false
      self.transformationPanelLeftLayoutConstraint?.constant = ancherDistance
    }
  }
 
  
  // MARK: Atom and bond selection
  // =====================================================================
    
  public func clearSelectionFor(object: Object)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomEditor = object as? AtomEditor
    {
      project.undoManager.setActionName(NSLocalizedString("Clear Selection", comment: ""))
      let previousAtomSelection = atomViewer.atomTreeController.selectedTreeNodes
      let previousBondSelection = (object as? BondEditor)?.bondSetController.selectedObjects ?? []
      self.setCurrentSelection(object: object, atomSelection: [], previousAtomSelection: previousAtomSelection, bondSelection: [], previousBondSelection: previousBondSelection)
  
      (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    }
  }
  
  func clearSelection()
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        let structure: RKRenderObject = crystalProjectData.renderStructures[i]
        self.setSelectionFor(object: structure as! Object, atomIndexSet: [], bondIndexSet: [], byExtendingSelection: false)
      }
      self.reloadRenderDataSelectedAtoms()
      
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: windowController)
    }
  }
  
  
  func setCurrentSelection(object: Object, atomSelection: Set<SKAtomTreeNode>, previousAtomSelection: Set<SKAtomTreeNode>, bondSelection: IndexSet, previousBondSelection: IndexSet)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      // save off the current selectedNode and current selection for undo/redo
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setCurrentSelection(object: object, atomSelection: previousAtomSelection, previousAtomSelection: atomSelection, bondSelection: previousBondSelection, previousBondSelection:  bondSelection)})
      project.undoManager.setActionName(NSLocalizedString("Change Selection", comment: ""))
   
      if let atomViewer = object as? AtomViewer
      {
        showTransformationPanel(oldSelectionEmpty: atomViewer.atomTreeController.selectedTreeNodes.isEmpty,newSelectionEmpty: atomSelection.isEmpty)
      
        atomViewer.atomTreeController.selectedTreeNodes = atomSelection
        
        // set the basis for the selected atoms once the selection is set and use that for subsequent translations and rotations
        atomViewer.recomputeSelectionBodyFixedBasis(index: -1)
      }
      
      if let bondViewer = object as? BondViewer
      {
        bondViewer.bondSetController.selectedObjects = bondSelection
      }
      
     
    
      self.renderViewController.reloadRenderDataSelectedAtoms()
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: object)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: object)
    }
  }
  
  public func setSelectionFor(object: Object, atomIndexSet: IndexSet, bondIndexSet: IndexSet, byExtendingSelection extending: Bool)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomViewer = object as? AtomViewer
    {
      var selectedAtomTreeNodes: Set<SKAtomTreeNode> = atomViewer.atomTreeController.selectedTreeNodes
      var selectedBonds: IndexSet = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      if (!extending)
      {
        selectedAtomTreeNodes = []
        selectedBonds = []
      }
      
      selectedBonds.formUnion(bondIndexSet)
      
      let nodes: [SKAtomTreeNode] = atomViewer.atomTreeController.flattenedLeafNodes()
      for index in atomIndexSet
      {
        selectedAtomTreeNodes.insert(nodes[index])
      }
      
      let asymmetricAtoms: Set<SKAsymmetricAtom> = Set(selectedAtomTreeNodes.map{$0.representedObject})
      
      // add also all the bonds that are connected to a selected atom
      if let bondViewer = object as? BondViewer
      {
        for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
        {
          if(asymmetricAtoms.contains(bond.atom1) ||
             asymmetricAtoms.contains(bond.atom2))
          {
            selectedBonds.insert(index)
          }
        }
      }
      
      let previousBondSelection = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      let previousAtomSelection = atomViewer.atomTreeController.selectedTreeNodes
      
      if selectedAtomTreeNodes != atomViewer.atomTreeController.selectedTreeNodes ||
         selectedBonds != previousBondSelection
      {
        project.undoManager.setActionName(NSLocalizedString("Change Selection", comment: ""))
        self.setCurrentSelection(object: object, atomSelection: selectedAtomTreeNodes, previousAtomSelection: previousAtomSelection, bondSelection: selectedBonds, previousBondSelection: previousBondSelection)
      }
     
      (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    }
  }
  
  // MARK: Selection
  // =====================================================================
  
  private func structureIdentifier(from pick: [Int32], objectType: Int) -> Int
  {
    if objectType == Int(ProteinRibbonSegmentSupport.ribbonPickObjectType)
    {
      return Int(pick[1])
    }
    return Int(pick[2])
  }
  
  private func ribbonTreeNode(for pick: [Int32], atomViewer: AtomViewer, selectSegment: Bool? = nil) -> SKAtomTreeNode?
  {
    let pickSegment: Bool = selectSegment ?? ribbonPickSelectsSegment
    return ProteinRibbonSegmentSupport.treeNodeForRibbonPick(segmentIndex: Int(pick[2]),
                                                             residueIndex: Int(pick[3]),
                                                             selectSegment: pickSegment,
                                                             in: atomViewer.atomTreeController,
                                                             mesh: (atomViewer as? ProteinRibbonStructureEditor)?.ribbonMesh)
  }
  
  func toggleRibbonSecondaryStructureSegmentSelection(_ pick: [Int32])
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource
    {
      let objectType: Int = Int(pick[0])
      guard objectType == Int(ProteinRibbonSegmentSupport.ribbonPickObjectType) else {return}
      
      let structureIdentifier: Int = structureIdentifier(from: pick, objectType: objectType)
      let structures: [RKRenderObject] = crystalProjectData.renderStructures
      
      if structureIdentifier >= 0, structureIdentifier < structures.count,
         let selectedStructure: Object = structures[structureIdentifier] as? Object,
         selectedStructure.isVisible,
         let atomViewer: AtomViewer = selectedStructure as? AtomViewer,
         let segmentNode: SKAtomTreeNode = ribbonTreeNode(for: pick, atomViewer: atomViewer, selectSegment: true)
      {
        self.toggleRibbonSecondaryStructureSegmentSelection(object: selectedStructure, segmentNode: segmentNode)
        self.reloadRenderDataSelectedAtoms()
        syncTransformationPanelToSelection(animated: true)
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: windowController)
      }
    }
  }
  
  func toggleRibbonSecondaryStructureSegmentSelection(object: Object, segmentNode: SKAtomTreeNode)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomViewer = object as? AtomViewer
    {
      var selectedTreeNodes: Set<SKAtomTreeNode> = atomViewer.atomTreeController.selectedTreeNodes
      var selectedBonds: IndexSet = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      let residueNodes: Set<SKAtomTreeNode> = Set(ProteinRibbonSegmentSupport.residueGroupNodes(in: segmentNode))
      
      if ProteinRibbonSegmentSupport.isSecondaryStructureSegmentSelected(segmentNode, in: selectedTreeNodes)
      {
        selectedTreeNodes.remove(segmentNode)
        selectedTreeNodes.subtract(residueNodes)
      }
      else
      {
        selectedTreeNodes.subtract(residueNodes)
        selectedTreeNodes.insert(segmentNode)
      }
      
      let asymmetricAtoms: Set<SKAsymmetricAtom> = Set(selectedTreeNodes.map{$0.representedObject})
      if let bondViewer = object as? BondViewer
      {
        selectedBonds = []
        for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
        {
          if asymmetricAtoms.contains(bond.atom1) || asymmetricAtoms.contains(bond.atom2)
          {
            selectedBonds.insert(index)
          }
        }
      }
      
      let previousAtomSelection = atomViewer.atomTreeController.selectedTreeNodes
      let previousBondSelection = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      project.undoManager.setActionName(NSLocalizedString("Change Selection", comment: ""))
      self.setCurrentSelection(object: object, atomSelection: selectedTreeNodes, previousAtomSelection: previousAtomSelection, bondSelection: selectedBonds, previousBondSelection: previousBondSelection)
      (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    }
  }
  
  func setRibbonTreeNodesSelection(object: Object, nodes: Set<SKAtomTreeNode>, byExtendingSelection extending: Bool)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomViewer = object as? AtomViewer
    {
      var selectedAtomTreeNodes: Set<SKAtomTreeNode> = atomViewer.atomTreeController.selectedTreeNodes
      var selectedBonds: IndexSet = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      if !extending
      {
        selectedAtomTreeNodes = []
        selectedBonds = []
      }
      
      selectedAtomTreeNodes.formUnion(nodes)
      
      let asymmetricAtoms: Set<SKAsymmetricAtom> = Set(selectedAtomTreeNodes.map{$0.representedObject})
      if let bondViewer = object as? BondViewer
      {
        for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
        {
          if asymmetricAtoms.contains(bond.atom1) || asymmetricAtoms.contains(bond.atom2)
          {
            selectedBonds.insert(index)
          }
        }
      }
      
      let previousBondSelection = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      let previousAtomSelection = atomViewer.atomTreeController.selectedTreeNodes
      
      if selectedAtomTreeNodes != atomViewer.atomTreeController.selectedTreeNodes ||
         selectedBonds != previousBondSelection
      {
        project.undoManager.setActionName(NSLocalizedString("Change Selection", comment: ""))
        self.setCurrentSelection(object: object, atomSelection: selectedAtomTreeNodes, previousAtomSelection: previousAtomSelection, bondSelection: selectedBonds, previousBondSelection: previousBondSelection)
      }
      
      (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    }
  }
  
  func setRibbonTreeNodeSelection(object: Object, node: SKAtomTreeNode, byExtendingSelection extending: Bool)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomViewer = object as? AtomViewer
    {
      var selectedAtomTreeNodes: Set<SKAtomTreeNode> = atomViewer.atomTreeController.selectedTreeNodes
      var selectedBonds: IndexSet = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      if !extending
      {
        selectedAtomTreeNodes = []
        selectedBonds = []
      }
      
      selectedAtomTreeNodes.insert(node)
      
      let asymmetricAtoms: Set<SKAsymmetricAtom> = Set(selectedAtomTreeNodes.map{$0.representedObject})
      if let bondViewer = object as? BondViewer
      {
        for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
        {
          if asymmetricAtoms.contains(bond.atom1) || asymmetricAtoms.contains(bond.atom2)
          {
            selectedBonds.insert(index)
          }
        }
      }
      
      let previousBondSelection = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      let previousAtomSelection = atomViewer.atomTreeController.selectedTreeNodes
      
      if selectedAtomTreeNodes != atomViewer.atomTreeController.selectedTreeNodes ||
         selectedBonds != previousBondSelection
      {
        project.undoManager.setActionName(NSLocalizedString("Change Selection", comment: ""))
        self.setCurrentSelection(object: object, atomSelection: selectedAtomTreeNodes, previousAtomSelection: previousAtomSelection, bondSelection: selectedBonds, previousBondSelection: previousBondSelection)
      }
      
      (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    }
  }
  
  func toggleRibbonTreeNodeSelection(object: Object, node: SKAtomTreeNode)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomViewer = object as? AtomViewer
    {
      var selectedTreeNodes: Set<SKAtomTreeNode> = atomViewer.atomTreeController.selectedTreeNodes
      var selectedBonds: IndexSet = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      
      if selectedTreeNodes.contains(node)
      {
        selectedTreeNodes.remove(node)
      }
      else
      {
        selectedTreeNodes.insert(node)
      }
      
      let asymmetricAtoms: Set<SKAsymmetricAtom> = Set(selectedTreeNodes.map{$0.representedObject})
      if let bondViewer = object as? BondViewer
      {
        selectedBonds = []
        for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
        {
          if asymmetricAtoms.contains(bond.atom1) || asymmetricAtoms.contains(bond.atom2)
          {
            selectedBonds.insert(index)
          }
        }
      }
      
      let previousAtomSelection = atomViewer.atomTreeController.selectedTreeNodes
      let previousBondSelection = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      project.undoManager.setActionName(NSLocalizedString("Change Selection", comment: ""))
      self.setCurrentSelection(object: object, atomSelection: selectedTreeNodes, previousAtomSelection: previousAtomSelection, bondSelection: selectedBonds, previousBondSelection: previousBondSelection)
      (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    }
  }
  
  func setObjectToSelection(_ pick: [Int32])
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource
    {
      let objectType: Int = Int(pick[0])
      
      if objectType == 0
      {
        clearSelection()
        return
      }
      
      let structureIdentifier: Int = structureIdentifier(from: pick, objectType: objectType)
      let pickedObject: Int = Int(pick[3])
                           
      let structures: [RKRenderObject] = crystalProjectData.renderStructures
      
      if structureIdentifier>=0, structureIdentifier < structures.count,
         let selectedStructure: Object = structures[structureIdentifier] as? Object
      {
        self.makeStructureCurrent(selectedStructure)
        
        // Plain click replaces the entire selection; only command/shift modify it.
        for structure in crystalProjectData.renderStructures.compactMap({ $0 as? Object }) where structure !== selectedStructure
        {
          self.setSelectionFor(object: structure, atomIndexSet: [], bondIndexSet: [], byExtendingSelection: false)
        }
        
        let numberOfReplicas: Int = max((selectedStructure as? Structure)?.numberOfReplicas() ?? selectedStructure.cell.totalNumberOfReplicas, 1)
        let nodes: [SKAtomTreeNode] = (selectedStructure as? AtomViewer)?.atomTreeController.flattenedLeafNodes() ?? []
        let atoms: [SKAtomCopy] = nodes.compactMap{$0.representedObject}.flatMap{$0.copies}.filter{$0.type == .copy}
                
        switch(objectType)
        {
        case 1:
          let atomIndex: Int = pickedObject / numberOfReplicas
          if pickedObject >= 0, atomIndex < atoms.count
          {
            let atomCopy: SKAtomCopy = atoms[atomIndex]
            let pickedAsymmetricAtom: Int = atomCopy.asymmetricIndex
            self.setSelectionFor(object: selectedStructure, atomIndexSet: IndexSet(integer: pickedAsymmetricAtom), bondIndexSet: [],  byExtendingSelection: false)
          }
        case 2:
          self.setSelectionFor(object: selectedStructure, atomIndexSet: [], bondIndexSet: IndexSet(integer: pickedObject), byExtendingSelection: false)
        case Int(ProteinRibbonSegmentSupport.ribbonPickObjectType):
          if let atomViewer: AtomViewer = selectedStructure as? AtomViewer,
             let treeNode: SKAtomTreeNode = ribbonTreeNode(for: pick, atomViewer: atomViewer)
          {
            self.setRibbonTreeNodeSelection(object: selectedStructure, node: treeNode, byExtendingSelection: false)
          }
        default:
          break
        }
      }
      
      self.reloadRenderDataSelectedAtoms()
      syncTransformationPanelToSelection(animated: true)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: windowController)
    }
  }
   
  func toggleSelection(_ pick: [Int32])
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource
    {
      let objectType: Int = Int(pick[0])
      let structureIdentifier: Int = structureIdentifier(from: pick, objectType: objectType)
      let pickedObject: Int = Int(pick[3])
         
      let structures: [RKRenderObject] = crystalProjectData.renderStructures
         
      if structureIdentifier>=0, structureIdentifier < structures.count,
         let selectedStructure: Object = structures[structureIdentifier] as? Object
      {
        let numberOfReplicas: Int = max((selectedStructure as? Structure)?.numberOfReplicas() ?? selectedStructure.cell.totalNumberOfReplicas, 1)
        let nodes: [SKAtomTreeNode] = (selectedStructure as? AtomViewer)?.atomTreeController.flattenedLeafNodes() ?? []
        let atoms: [SKAtomCopy] = nodes.compactMap{$0.representedObject}.flatMap{$0.copies}.filter{$0.type == .copy}
       
        if selectedStructure.isVisible
        {
          switch(objectType)
          {
          case 1:
            let atomIndex: Int = pickedObject / numberOfReplicas
            if pickedObject >= 0, atomIndex < atoms.count
            {
              let atomCopy: SKAtomCopy = atoms[atomIndex]
              let pickedAsymmetricAtom: Int = atomCopy.asymmetricIndex
              self.toggleAtomSelectionFor(object: selectedStructure, indexSet: IndexSet(integer: pickedAsymmetricAtom))
              self.reloadRenderDataSelectedAtoms()
              NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: windowController)
            }
          case 2:
            // for a picked bond, 'pickedObject' is the index of the asymmetric bond itself
            if let bondViewer = selectedStructure as? BondEditor,
               pickedObject >= 0, pickedObject < bondViewer.bondSetController.arrangedObjects.count
            {
              let asymmetricBond: SKAsymmetricBond = bondViewer.bondSetController.arrangedObjects[pickedObject]
              let selectedAtoms: Set<SKAsymmetricAtom> = Set(bondViewer.atomTreeController.selectedTreeNodes.map{$0.representedObject})
              if bondViewer.bondSetController.selectedObjects.contains(pickedObject) &&
                (selectedAtoms.contains(asymmetricBond.atom1) || selectedAtoms.contains(asymmetricBond.atom2))
              {
                // deselecting a selected bond while one of these atoms is selected is forbidden
                return
              }
              self.toggleBondSelectionFor(object: selectedStructure , indexSet: IndexSet(integer: pickedObject))
              self.reloadRenderDataSelectedInternalBonds()
            }
            NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: windowController)
          case Int(ProteinRibbonSegmentSupport.ribbonPickObjectType):
            if let atomViewer: AtomViewer = selectedStructure as? AtomViewer,
               let treeNode: SKAtomTreeNode = ribbonTreeNode(for: pick, atomViewer: atomViewer)
            {
              self.toggleRibbonTreeNodeSelection(object: selectedStructure, node: treeNode)
              self.reloadRenderDataSelectedAtoms()
              NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: windowController)
            }
          default:
            break
          }
        }
      }
    }
  }
  
  public func toggleAtomSelectionFor(object: Object, indexSet: IndexSet)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomViewer = object as? AtomViewer
    {
      var selectedTreeNodes: Set<SKAtomTreeNode> = atomViewer.atomTreeController.selectedTreeNodes
      var selectedBonds: IndexSet = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
    
      let nodes: [SKAtomTreeNode] = atomViewer.atomTreeController.flattenedLeafNodes()
      for index in indexSet
      {
        let treeNode: SKAtomTreeNode = nodes[index]
        if (atomViewer.atomTreeController.selectedTreeNodes.contains(treeNode))
        {
          selectedTreeNodes.remove(treeNode)
          
          if let bondViewer: BondEditor = object as? BondEditor
          {
            for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
            {
              if((treeNode.representedObject === bond.atom1) ||
                 (treeNode.representedObject === bond.atom2))
              {
                selectedBonds.remove(index)
              }
            }
          }
        }
        else
        {
          selectedTreeNodes.insert(treeNode)
          
          if let bondViewer: BondViewer = object as? BondViewer
          {
            for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
            {
              if((treeNode.representedObject === bond.atom1) ||
                 (treeNode.representedObject === bond.atom2))
              {
                selectedBonds.insert(index)
              }
            }
          }
        }
      }
      
      // correctBondSelectionDueToAtomSelection
      let selectedAtoms: Set<SKAsymmetricAtom> = Set(selectedTreeNodes.map{$0.representedObject})
      if let bondViewer: BondViewer = object as? BondViewer
      {
        for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
        {
          if(selectedAtoms.contains(bond.atom1) || selectedAtoms.contains(bond.atom2))
          {
            selectedBonds.insert(index)
          }
        }
      }
    
      project.undoManager.setActionName(NSLocalizedString("Toggle Atom Selection", comment: ""))
      let previousAtomSelection = (object as? AtomViewer)?.atomTreeController.selectedTreeNodes ?? []
      let previousBondSelection = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
      self.setCurrentSelection(object: object, atomSelection: selectedTreeNodes, previousAtomSelection: previousAtomSelection, bondSelection: selectedBonds, previousBondSelection: previousBondSelection)
    
      (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    }
  }
  

  public func toggleBondSelectionFor(object: Object, indexSet: IndexSet)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomViewer = object as? AtomViewer,
       let bondViewer: BondViewer = object as? BondViewer
    {
      var selectedInternalBonds: IndexSet = bondViewer.bondSetController.selectedObjects

      for index in indexSet
      {
        if (bondViewer.bondSetController.selectedObjects.contains(index))
        {
          selectedInternalBonds.remove(index)
        }
        else
        {
          selectedInternalBonds.insert(index)
        }
      }
      project.undoManager.setActionName(NSLocalizedString("Toggle Bond Selection", comment: ""))
      self.setCurrentSelection(object: object, atomSelection: atomViewer.atomTreeController.selectedTreeNodes, previousAtomSelection: atomViewer.atomTreeController.selectedTreeNodes, bondSelection: selectedInternalBonds, previousBondSelection: bondViewer.bondSetController.selectedObjects)
    
      //(self.view as? RenderTabView)?.evaluateSelectionAnimation()
    }
  }
  
  // MARK: Delete/insert atoms and bonds
  // =====================================================================
  
  func deleteSelectedObjectsFor(deletedData: [AtomAndBondsChangeDataStructure])
  {
    if  let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      project.undoManager.registerUndo(withTarget: self, handler: {$0.insertSelectedObjectsIn(insertedData: deletedData.map{$0.reversed()})})
       
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Delete Atoms", comment:""))
      }
       
      for data in deletedData
      {
        if let bondViewer: BondEditor = data.object as? BondEditor
        {
          bondViewer.bondSetController.arrangedObjects.remove(at: data.indexSet)
          bondViewer.bondSetController.tag()
          bondViewer.bondSetController.selectedObjects = []
        }
        
        if let atomViewer: AtomEditor = data.object as? AtomEditor
        {
          for atom in data.atoms
          {
            atomViewer.atomTreeController.removeNode(atom)
          }
          atomViewer.atomTreeController.tag()
          atomViewer.atomTreeController.selectedTreeNodes = []
        }
        
        data.object.reComputeBoundingBox()
         
        project.isEdited = true
         
        syncTransformationPanelToSelection(animated: true)
        self.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [data.object])
         
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: data.object)
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: data.object)
      }
      
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      
      self.renderViewController.reloadData()
       
      (self.view as? RenderTabView)?.evaluateSelectionAnimation()
       
      clearMeasurement()
    }
  }
   
   
  func insertSelectedObjectsIn(insertedData: [AtomAndBondsChangeDataStructure])
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      project.undoManager.registerUndo(withTarget: self, handler: {$0.deleteSelectedObjectsFor(deletedData: insertedData.map{$0.reversed()})})
       
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Insert Atoms", comment: ""))
      }
       
      for data in insertedData
      {
        if let atomViewer: AtomEditor = data.object as? AtomEditor
        {
          for (index, atom) in data.atoms.enumerated()
          {
            atomViewer.atomTreeController.insertNode(atom, atArrangedObjectIndexPath: data.indexPaths[index])
            atomViewer.atomTreeController.selectedTreeNodes.insert(atom)
          }
          atomViewer.atomTreeController.tag()
        }
        
        if let bondViewer: BondEditor = data.object as? BondEditor
        {
          bondViewer.bondSetController.arrangedObjects.insertItems(data.selectedBonds, atIndexes: data.indexSet)
          bondViewer.bondSetController.selectedObjects.formUnion(data.indexSet)
          bondViewer.bondSetController.tag()
        }
        
        syncTransformationPanelToSelection(animated: true)
       
        self.proxyProject?.representedObject.isEdited = true
       
        // after a delete, and before an undo, the style, colors, and forcefields potentially could change and update. Therefore: re-apply these at undo.
        if let structure: Structure = data.object as? Structure
        {
          structure.applyRepresentationStyle()
          if let document: iRASPADocument = self.windowController?.currentDocument
          {
            structure.applyRepresentationColorOrder(colorSets: document.colorSets)
            structure.applyRepresentationForceField(forceFieldSets: document.forceFieldSets)
          }
        }
        
        self.invalidateIsosurface(cachedIsosurfaces: [data.object])
        self.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [data.object])
         
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: data.object)
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: data.object)
      }
      
      self.renderViewController.reloadData()
       
      (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    }
  }
   
   
  
  // MARK: Atom color overrides
  // =====================================================================
  
  private func selectedAtomsPerStructure() -> [(structure: Structure, atoms: [SKAsymmetricAtom])]
  {
    guard let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode else {return []}
    
    return project.renderStructures.compactMap{$0 as? Structure}.compactMap{structure in
      var seen: Set<ObjectIdentifier> = []
      let atoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.flatMap{$0.flattenedLeafNodes()}.map{$0.representedObject}.filter{seen.insert(ObjectIdentifier($0)).inserted}
      return atoms.isEmpty ? nil : (structure, atoms)
    }
  }
  
  @objc func setColorOfSelectedAtoms(_ sender: NSMenuItem)
  {
    let selection: [(structure: Structure, atoms: [SKAsymmetricAtom])] = self.selectedAtomsPerStructure()
    guard let firstAtom: SKAsymmetricAtom = selection.first?.atoms.first else {return}
    
    // picked colors go to these atoms for as long as they remain the selection
    let targets: Set<ObjectIdentifier> = Set(selection.flatMap{$0.atoms}.map{ObjectIdentifier($0)})
    AtomColorPicker.run(in: self.view, initialColor: firstAtom.color,
      isStillValid: { [weak self] in
        guard let self = self else {return false}
        return Set(self.selectedAtomsPerStructure().flatMap{$0.atoms}.map{ObjectIdentifier($0)}) == targets
      },
      apply: { [weak self] color, isFirstChange in
        for (structure, atoms) in selection
        {
          self?.setColorOverrides(Array(repeating: color, count: atoms.count), of: atoms, in: structure, registerUndo: isFirstChange)
        }
      })
  }
  
  @objc func resetColorOfSelectedAtoms(_ sender: NSMenuItem)
  {
    for (structure, atoms) in self.selectedAtomsPerStructure()
    {
      self.setColorOverrides(Array(repeating: nil, count: atoms.count), of: atoms, in: structure)
    }
  }
  
  func setColorOverrides(_ colorOverrides: [NSColor?], of asymmetricAtoms: [SKAsymmetricAtom], in structure: Structure, registerUndo: Bool = true)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      if registerUndo
      {
        let oldColorOverrides: [NSColor?] = asymmetricAtoms.map{$0.colorOverride}
        project.undoManager.registerUndo(withTarget: self, handler: {$0.setColorOverrides(oldColorOverrides, of: asymmetricAtoms, in: structure)})
        if !project.undoManager.isUndoing
        {
          project.undoManager.setActionName(NSLocalizedString("Change Atom Color", comment: ""))
        }
      }
      
      structure.setColorOverrides(colorOverrides, for: asymmetricAtoms, colorSets: document.colorSets)

      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
      self.reloadData()
      self.redraw()
      
      self.proxyProject?.representedObject.isEdited = true
      self.windowController?.currentDocument?.updateChangeCount(.changeDone)
    }
  }
  
  @IBAction func selectionInversion(_ sender: NSMenuItem)
  {
    if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode,
      let proxyProject: ProjectTreeNode = proxyProject, proxyProject.isEnabled
    {
      for scene: Scene in project.sceneList.scenes
      {
        for movie in scene.movies
        {
          for structure in movie.allObjects
          {
            if let structure = structure as? Structure
            {
              if structure.isVisible
              {
                self.setCurrentSelection(object: structure, atomSelection: structure.atomTreeController.invertedSelection, previousAtomSelection:   structure.atomTreeController.selectedTreeNodes, bondSelection: structure.bondSetController.invertedSelection, previousBondSelection:   structure.bondSetController.selectedObjects)
              }
            }
          }
        }
      }
      
      
      (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    }
  }
  
  func clearMeasurement()
  {
    if let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode
    {
      project.measurementTreeNodes = []
      self.renderViewController.reloadRenderMeasurePointsData()
      self.renderViewController.redraw()
    }
  }

  func addAtomToMeasurement(_ pick: [Int32])
  {
    if (pick[0] == 1)
    {
      if let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode
      {
        let structureIdentifier: Int = Int(pick[2])
        let pickedObject: Int = Int(pick[3])
        
        let structures: [RKRenderObject] = project.renderStructures
        
        if structureIdentifier>=0, structureIdentifier < structures.count,
           let structure: Object = structures[structureIdentifier] as? Structure
        {
          let replicaPosition: SIMD3<Int32> = structure.cell.replicaFromIndex(pickedObject)
          
          let numberOfReplicas: Int = (structure as! Structure).numberOfReplicas()
          let nodes: [SKAtomTreeNode] = (structure as! Structure).atomTreeController.flattenedLeafNodes()
          
          let atoms: [SKAtomCopy] = nodes.compactMap{$0.representedObject}.flatMap{$0.copies}.filter{$0.type == .copy}
          
          if project.measurementTreeNodes.count < 4
          {
            let node: SKAtomCopy = atoms[pickedObject / numberOfReplicas]
            let atomInfo = (structure, node, replicaPosition)
            project.measurementTreeNodes.append(atomInfo)
          }
          
          if project.measurementTreeNodes.count == 2
          {
            let distance: (Double, Double?) = Structure.distance(project.measurementTreeNodes[0], project.measurementTreeNodes[1])
            let distanceString: String = "\(distance.0)" + (distance.1 == nil ? "" : " (periodic: \(distance.1!))")
            LogQueue.shared.info(destination: self.windowController, message: "Distance between atoms [\(project.measurementTreeNodes[0].copy.tag),   \(project.measurementTreeNodes[1].copy.tag)] is \(distanceString)")
          }
          else if project.measurementTreeNodes.count == 3
          {
            let distance1: (Double, Double?) = Structure.distance(project.measurementTreeNodes[0], project.measurementTreeNodes[1])
            let distanceString1: String = "\(distance1.0)" + (distance1.1 == nil ? "" : " (periodic: \(distance1.1!))")
            let distance2: (Double, Double?) = Structure.distance(project.measurementTreeNodes[1], project.measurementTreeNodes[2])
            let distanceString2: String = "\(distance2.0)" + (distance2.1 == nil ? "" : " (periodic: \(distance2.1!))")
            let bendAngle: (Double, Double?) = Structure.bendAngle(project.measurementTreeNodes[0], project.measurementTreeNodes[1], project.measurementTreeNodes[2])
            let bendAngleString: String = "\(bendAngle.0 * 180.0/Double.pi)" + (bendAngle.1 == nil ? "" : " (periodic: \(bendAngle.1! * 180.0/Double.pi))")
            LogQueue.shared.info(destination: self.windowController, message: "Distances between atoms [\(project.measurementTreeNodes[0].copy.tag),   \(project.measurementTreeNodes[1].copy.tag), \(project.measurementTreeNodes[2].copy.tag)] are [\(distanceString1), \(distanceString2)]; Bend angle between the   atoms is \(bendAngleString)")
          }
          else if project.measurementTreeNodes.count == 4
          {
            let distance1: (Double, Double?) = Structure.distance(project.measurementTreeNodes[0], project.measurementTreeNodes[1])
            let distanceString1: String = "\(distance1.0)" + (distance1.1 == nil ? "" : " (periodic: \(distance1.1!))")
            let distance2: (Double, Double?) = Structure.distance(project.measurementTreeNodes[1], project.measurementTreeNodes[2])
            let distanceString2: String = "\(distance2.0)" + (distance2.1 == nil ? "" : " (periodic: \(distance2.1!))")
            let distance3: (Double, Double?) = Structure.distance(project.measurementTreeNodes[2], project.measurementTreeNodes[3])
            let distanceString3: String = "\(distance3.0)" + (distance3.1 == nil ? "" : " (periodic: \(distance3.1!))")
            let bendAngle1: (Double, Double?) = Structure.bendAngle(project.measurementTreeNodes[0], project.measurementTreeNodes[1], project.measurementTreeNodes[2])
            let bendAngleString1: String = "\(bendAngle1.0 * 180.0/Double.pi)" + (bendAngle1.1 == nil ? "" : " (periodic: \(bendAngle1.1! * 180.0/Double.pi))")
            let bendAngle2: (Double, Double?) = Structure.bendAngle(project.measurementTreeNodes[1], project.measurementTreeNodes[2], project.measurementTreeNodes[3])
            let bendAngleString2: String = "\(bendAngle2.0 * 180.0/Double.pi)" + (bendAngle2.1 == nil ? "" : " (periodic: \(bendAngle2.1! * 180.0/Double.pi))")
            let dihedralAngle: (Double, Double?) = Structure.dihedralAngle(project.measurementTreeNodes[0],project.measurementTreeNodes[1], project.measurementTreeNodes[2],   project.measurementTreeNodes[3])
            let dihedralAngleString: String = "\(dihedralAngle.0 * 180.0/Double.pi)" + (dihedralAngle.1 == nil ? "" : " (periodic: \(dihedralAngle.1! * 180.0/Double.pi))")
            LogQueue.shared.info(destination: self.windowController, message: "Distances between atoms [\(project.measurementTreeNodes[0].copy.tag),   \(project.measurementTreeNodes[1].copy.tag), \(project.measurementTreeNodes[2].copy.tag), \(project.measurementTreeNodes[3].copy.tag)] are   [\(distanceString1), \(distanceString2) \(distanceString3)]; Bend angles between the atoms are [\(bendAngleString1), \(bendAngleString2)]; Dihedral angle   between the atoms is \(dihedralAngleString)")
          }
          
          self.renderViewController.reloadRenderMeasurePointsData()
          self.renderViewController.redraw()
        }
      }
    }
  }
  
  // MARK: RKRenderViewSelectionDelegate protocol
  // =====================================================================
  
  // undo for large-changes: completely replace all atoms and bonds by new ones
  func setStructureState(structure: Structure, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      let oldAtoms: SKAtomTreeController = structure.atomTreeController
      let oldBonds: SKBondSetController = structure.bondSetController
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setStructureState(structure: structure, atoms: oldAtoms, bonds: oldBonds)})
      
      structure.atomTreeController = atoms
      structure.bondSetController = bonds
      
      structure.reComputeBoundingBox()
      
      structure.setRepresentationColorScheme(scheme: structure.atomColorSchemeIdentifier, colorSets: document.colorSets)
      structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
      
      self.invalidateIsosurface(cachedIsosurfaces: [structure])
      self.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      
      self.reloadData()
      self.redraw()
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
    }
  }
  
  private func ribbonDragSelectionNodes(for structure: Structure, filter: (SIMD3<Double>) -> Bool) -> Set<SKAtomTreeNode>
  {
    let backbone: ProteinBackbone
    let drawRibbon: Bool
    let atomViewer: AtomViewer
    
    if let protein: Protein = structure as? Protein
    {
      backbone = protein.backbone
      drawRibbon = protein.drawRibbon
      guard let viewer: AtomViewer = protein as? AtomViewer else {return []}
      atomViewer = viewer
    }
    else if let proteinCrystal: ProteinCrystal = structure as? ProteinCrystal
    {
      backbone = proteinCrystal.backbone
      drawRibbon = proteinCrystal.drawRibbon
      guard let viewer: AtomViewer = proteinCrystal as? AtomViewer else {return []}
      atomViewer = viewer
    }
    else
    {
      return []
    }
    
    guard drawRibbon else {return []}
    
    if ribbonPickSelectsSegment
    {
      return ProteinRibbonSegmentSupport.filterSegmentTreeNodes(in: atomViewer.atomTreeController,
                                                                backbone: backbone,
                                                                contentShift: structure.cell.contentShift,
                                                                orientation: structure.orientation,
                                                                boundingBoxCenter: structure.cell.boundingBox.center,
                                                                origin: structure.origin,
                                                                filter: filter)
    }
    
    return ProteinRibbonSegmentSupport.filterResidueTreeNodes(in: atomViewer.atomTreeController,
                                                              backbone: backbone,
                                                              contentShift: structure.cell.contentShift,
                                                              orientation: structure.orientation,
                                                              boundingBoxCenter: structure.cell.boundingBox.center,
                                                              origin: structure.origin,
                                                              filter: filter)
  }
  
  func selectInRectangle(_ rect: NSRect, inViewPort bounds: NSRect, byExtendingSelection extending: Bool)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
       let camera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
    {
      let Points0: SIMD3<Double> = camera.myGluUnProject(SIMD3<Double>(x: Double(rect.origin.x), y: Double(rect.origin.y), z: 0.0), inViewPort: bounds)
      let Points1: SIMD3<Double> = camera.myGluUnProject(SIMD3<Double>(x: Double(rect.origin.x), y: Double(rect.origin.y), z: 1.0), inViewPort: bounds)
      
      let Points2: SIMD3<Double> = camera.myGluUnProject(SIMD3<Double>(x: Double(rect.origin.x), y: Double(rect.origin.y+rect.size.height), z: 0.0), inViewPort: bounds)
      let Points3: SIMD3<Double> = camera.myGluUnProject(SIMD3<Double>(x: Double(rect.origin.x), y: Double(rect.origin.y+rect.size.height), z: 1.0), inViewPort: bounds)
      
      let Points4: SIMD3<Double> = camera.myGluUnProject(SIMD3<Double>(x: Double(rect.origin.x+rect.size.width), y: Double(rect.origin.y+rect.size.height), z: 0.0), inViewPort: bounds)
      let Points5: SIMD3<Double> = camera.myGluUnProject(SIMD3<Double>(x: Double(rect.origin.x+rect.size.width), y: Double(rect.origin.y+rect.size.height), z: 1.0), inViewPort: bounds)
      
      let Points6: SIMD3<Double> = camera.myGluUnProject(SIMD3<Double>(x: Double(rect.origin.x+rect.size.width), y: Double(rect.origin.y), z: 0.0), inViewPort: bounds)
      let Points7: SIMD3<Double> = camera.myGluUnProject(SIMD3<Double>(x: Double(rect.origin.x+rect.size.width), y: Double(rect.origin.y), z: 1.0), inViewPort: bounds)
      
      let FrustrumPlane0: SIMD3<Double> = normalize(cross(Points0 - Points1, Points0 - Points2))
      let FrustrumPlane1: SIMD3<Double> = normalize(cross(Points2 - Points3, Points2 - Points4))
      let FrustrumPlane2: SIMD3<Double> = normalize(cross(Points4 - Points5, Points4 - Points6))
      let FrustrumPlane3: SIMD3<Double> = normalize(cross(Points6 - Points7, Points6 - Points0))
      
      let closure: (SIMD3<Double>) -> Bool = { (position) -> Bool in
        return ((dot(position-Points0,FrustrumPlane0)<0.0) && (dot(position-Points2,FrustrumPlane1)<0.0) &&
          (dot(position-Points4,FrustrumPlane2)<0.0) && (dot(position-Points6,FrustrumPlane3)<0.0))}
      
      for i in 0..<crystalProjectData.renderStructures.count
      {
        let structure: RKRenderObject = crystalProjectData.renderStructures[i]
        if let structure: Structure = structure as? Structure, structure.isVisible
        {
          if let ribbonSource: RKRenderRibbonSource = structure as? RKRenderRibbonSource,
             ribbonSource.drawRibbon,
             structure is Protein || structure is ProteinCrystal
          {
            let selectedNodes: Set<SKAtomTreeNode> = ribbonDragSelectionNodes(for: structure, filter: closure)
            if !extending
            {
              for otherStructure in crystalProjectData.renderStructures.compactMap({ $0 as? Object }) where otherStructure !== structure
              {
                self.setSelectionFor(object: otherStructure, atomIndexSet: [], bondIndexSet: [], byExtendingSelection: false)
              }
            }
            self.setRibbonTreeNodesSelection(object: structure, nodes: selectedNodes, byExtendingSelection: extending)
          }
          else
          {
            let indexSetAtoms: IndexSet = structure.filterCartesianAtomPositions(closure)
            let indexSetInternalBonds: IndexSet = structure.filterCartesianBondPositions(closure)
            
            self.setSelectionFor(object: structure, atomIndexSet: indexSetAtoms, bondIndexSet: indexSetInternalBonds, byExtendingSelection: extending)
          }
        }
      }
      self.reloadRenderDataSelectedAtoms()
      self.reloadRenderDataSelectedInternalBonds()
    }
  }

  
  func cameraProjectionDidChange()
  {
    let notification: Notification = Notification(name: Notification.Name(CameraNotificationStrings.projectionDidChangeNotification), object: windowController)
    NotificationQueue(notificationCenter: NotificationCenter.default).enqueue(notification, postingStyle: NotificationQueue.PostingStyle.whenIdle)
  }
 
  func cameraDidChange()
  {
    let notification: Notification = Notification(name: Notification.Name(CameraNotificationStrings.didChangeNotification), object: self)
    NotificationQueue(notificationCenter: NotificationCenter.default).enqueue(notification, postingStyle: NotificationQueue.PostingStyle.whenIdle)
  }
  
  func modifyAtomsFor(structure: Structure)
  {
    if  let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      project.undoManager.registerUndo(withTarget: self, handler: {$0.modifyAtomsFor(structure: structure)})
    }
  }
  
  func rotateSelection(by: SIMD3<Double>)
  {
    
  }
  
  
  
  // MARK: Context Menu
  // =====================================================================
  
  func menuNeedsUpdate(_ menu: NSMenu)
  {
    
  }
  
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool
  {
    if (menuItem.action == #selector(toggleSequenceStrip(_:)))
    {
      menuItem.title = sequenceStripMenuTitle
      menuItem.state = showsSequenceStrip ? .on : .off
      return true
    }
    
    if (menuItem.action == #selector(setColorOfSelectedAtoms(_:)))
    {
      return (self.proxyProject?.isEnabled ?? false) && !self.selectedAtomsPerStructure().isEmpty
    }
    
    if (menuItem.action == #selector(resetColorOfSelectedAtoms(_:)))
    {
      return (self.proxyProject?.isEnabled ?? false) && self.selectedAtomsPerStructure().contains(where: {$0.atoms.contains(where: {$0.colorOverride != nil})})
    }
    
    if (menuItem.action == #selector(copy(_:)))
    {
      return true
    }
    
    if (menuItem.action == #selector(paste(_:)))
    {
      return true
    }
    
    if (menuItem.action == #selector(cut(_:)))
    {
      return true
    }
    
    if (menuItem.action == #selector(setCameraToOrthographic))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode,
         let camera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
      {
        menuItem.state = (camera.frustrumType == .perspective) ? NSControl.StateValue.off : NSControl.StateValue.on
        return true
      }
      return true
    }
    
    if (menuItem.action == #selector(setCameraToPerspective))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode,
         let camera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
      {
        menuItem.state = (camera.frustrumType == .perspective) ? NSControl.StateValue.on : NSControl.StateValue.off
        return true
      }
      return false
    }
    
    if (menuItem.action == #selector(resetCamera))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode,
         let _ = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
      {
        return true
      }
      return false
    }
    
    if (menuItem.action == #selector(resetCameraToX))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode,
        let _ = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
      {
        return true
      }
      return false
    }
    
    if (menuItem.action == #selector(resetCameraToY))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode,
        let _ = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
      {
        return true
      }
      return false
    }
    
    if (menuItem.action == #selector(resetCameraToZ))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode,
        let _ = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
      {
        return true
      }
      return false
    }
    
    if (menuItem.action == #selector(toggleBoundingBox))
    {
      if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
      {
        menuItem.state = (project.showBoundingBox == true) ? NSControl.StateValue.on : NSControl.StateValue.off
        return true
      }
      return false
    }
      
    if (menuItem.action == #selector(selectionInversion(_:)))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
      {
        return true
      }
      return false
    }
    
    if (menuItem.action == #selector(exportToCIF(_:)))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
      {
        return true
      }
      return false
    }
    
    if (menuItem.action == #selector(exportToPDB(_:)))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
      {
        return true
      }
      return false
    }
    
    if (menuItem.action == #selector(exportToXYZ(_:)))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
      {
        return true
      }
      return false
    }
    
    if (menuItem.action == #selector(exportToVASP(_:)))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
      {
        return true
      }
      return false
    }
    
    if (menuItem.action == #selector(computeHighQualityAmbientOcclusion))
    {
      if let _: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
      {
        return true
      }
      return false
    }

    return true
  }
  
  @IBAction func resetCamera(_ sender: NSMenuItem)
  {
    if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
    {
      // recompute bounding-box
      project.renderCamera?.boundingBox = project.renderBoundingBox
      project.renderCamera?.resetCameraDistance()
      self.cameraDidChange()
      
      self.renderViewController.redraw()
    }
  }
  
  @IBAction func resetCameraToX(_ sender: NSMenuItem)
  {
    if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
    {
      // recompute bounding-box
      project.renderCamera?.boundingBox = project.renderBoundingBox
      project.renderCamera?.resetDirectionType = .plus_X
      project.renderCamera?.resetCameraToDirection()
      project.renderCamera?.resetCameraDistance()
      self.cameraDidChange()
      self.cameraProjectionDidChange()
      
      self.renderViewController.redraw()
    }
  }
  
  @IBAction func resetCameraToY(_ sender: NSMenuItem)
  {
    if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
    {
      // recompute bounding-box
      project.renderCamera?.boundingBox = project.renderBoundingBox
      project.renderCamera?.resetDirectionType = .plus_Y
      project.renderCamera?.resetCameraToDirection()
      project.renderCamera?.resetCameraDistance()
      self.cameraDidChange()
      self.cameraProjectionDidChange()
      
      self.renderViewController.redraw()
    }
  }
  
  @IBAction func resetCameraToZ(_ sender: NSMenuItem)
  {
    if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
    {
      // recompute bounding-box
      project.renderCamera?.boundingBox = project.renderBoundingBox
      project.renderCamera?.resetDirectionType = .plus_Z
      project.renderCamera?.resetCameraToDirection()
      project.renderCamera?.resetCameraDistance()
      self.cameraDidChange()
      self.cameraProjectionDidChange()
      
      self.renderViewController.redraw()
    }
  }
  
  @IBAction func toggleBoundingBox(_ sender: NSMenuItem)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
       let cameraBoundingBoxMenuItem = cameraBoundingBoxMenuItem
    {
      if cameraBoundingBoxMenuItem.state == .off
      {
        cameraBoundingBoxMenuItem.state = .on
        crystalProjectData.showBoundingBox = true
      }
      else
      {
        cameraBoundingBoxMenuItem.state = .off
        crystalProjectData.showBoundingBox = false
      }
      self.renderViewController.redraw()
    }
  }
  
 
  
  @IBAction func setCameraToOrthographic(_ sender: NSMenuItem)
  {
    if let renderCamera: RKCamera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
    {
      renderCamera.setCameraToOrthographic()
      self.cameraProjectionDidChange()
      self.renderViewController.redraw()
    }
  }
  
  @objc func setCameraToPerspective(_ sender: NSMenuItem)
  {
    if let renderCamera: RKCamera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
    {
      renderCamera.setCameraToPerspective()
      self.cameraProjectionDidChange()
      
      self.renderViewController.redraw()
    }
  }
  
  @IBAction func computeHighQualityAmbientOcclusion(_ sender: NSMenuItem)
  {
    self.renderViewController.invalidateCachedAmbientOcclusionTextures()
    self.renderViewController.reloadData(ambientOcclusionQuality: .picture)
    self.renderViewController.redraw()
  }
  
  // MARK: Tooltip
  // =====================================================================
  
  @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String
  {
    let pick: [Int32] = pickPoint(locationInWindow: view.convert(point, to: nil))
    
    if pick[0] == ProteinRibbonSegmentSupport.ribbonPickObjectType
    {
      if let crystalProjectData: RKRenderDataSource = self.renderDataSource
      {
        let structureIdentifier: Int = Int(pick[1])
        let segmentIndex: Int = Int(pick[2])
        let residueIndex: Int = Int(pick[3])
        let structures: [RKRenderObject] = crystalProjectData.renderStructures
        
        if structureIdentifier >= 0 && structureIdentifier < structures.count,
           let structure: Structure = structures[structureIdentifier] as? Structure,
           structure.isVisible,
           let atomViewer: AtomViewer = structure as? AtomViewer
        {
          let ribbonMesh: RKRibbonMesh? = (structure as? ProteinRibbonStructureEditor)?.ribbonMesh
          let segmentName: String = ProteinRibbonSegmentSupport.treeNodeForSegment(at: segmentIndex, in: atomViewer.atomTreeController, mesh: ribbonMesh)?.representedObject.displayName ?? "segment \(segmentIndex)"
          let residueName: String = ProteinRibbonSegmentSupport.treeNodeForResidue(at: residueIndex, in: atomViewer.atomTreeController, mesh: ribbonMesh)?.representedObject.displayName ?? "residue \(residueIndex)"
          return "structure: \(structure.displayName), segment: \(segmentName), residue: \(residueName)"
        }
      }
    }
    else if (pick[0] == 1)
    {
      if let crystalProjectData: RKRenderDataSource = self.renderDataSource
      {
        let structureIdentifier: Int = Int(pick[2])
        let pickedAtom: Int = Int(pick[3])
        
        let structures: [RKRenderObject] = crystalProjectData.renderStructures
        
        if structureIdentifier >= 0 && structureIdentifier < structures.count,
           let structure: Structure = structures[structureIdentifier] as? Structure,
           structure.isVisible,
           structure.drawAtoms
        {
          let numberOfReplicas: Int = max(structure.numberOfReplicas(), 1)
          let nodes: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
          let atoms: [SKAtomCopy] = nodes.compactMap{$0.representedObject}.flatMap{$0.copies}.filter{$0.type == .copy}
          let atomIndex: Int = pickedAtom / numberOfReplicas
          if pickedAtom >= 0, atomIndex < atoms.count
          {
            let atom: SKAtomCopy = atoms[atomIndex]
            if atom.asymmetricParentAtom.isVisible
            {
              return "structure: \(structure.displayName), atom: \(atom.asymmetricIndex) (\(atom.asymmetricParentAtom.displayName)), position: \(atom.position.x), \(atom.position.y), \(atom.position.z)"
            }
          }
        }
      }
    }
    return ""
  }

 
  // MARK: Mouse handling
  // =====================================================================
  
  
  var startTime: UInt64 = 0
  
  public override func mouseDown(with event: NSEvent)
  {
    startTime = mach_absolute_time()
    
    startPoint = self.view.convert(event.locationInWindow, from: nil)
    
    let modifiers: NSEvent.ModifierFlags = deviceIndependentModifierFlags(for: event)
    ribbonPickSelectsSegment = modifiers.contains(.option) &&
                               !modifiers.contains(.command)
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
      pickedDepth = pickDepth(startPoint!)
    }
    else if modifiers.contains(NSEvent.ModifierFlags.option) &&
            !modifiers.contains(NSEvent.ModifierFlags.command)
    {
      tracking = .measurement
    }
    else
    {
      tracking = .mouseClickWithoutKeyModifiers
    }
    
    if let view: RenderTabView = self.view as? RenderTabView,
       let layer: CALayer = view.layer
    {
      if tracking == .newSelection
      {
        view.shapeLayerNewSelection.path = CGMutablePath()
        layer.addSublayer(view.shapeLayerNewSelection)
      }
      else if tracking == .addToSelection
      {
        view.shapeLayerAddSelection.path = CGMutablePath()
        layer.addSublayer(view.shapeLayerAddSelection)
      
        // create animation for the layer
        let dashAnimation:CABasicAnimation = CABasicAnimation(keyPath: "lineDashPhase")
        dashAnimation.fromValue = 0.0
        dashAnimation.toValue = 15.0
        dashAnimation.duration = 0.75
        dashAnimation.repeatCount = Float.infinity
        view.shapeLayerAddSelection.add(dashAnimation, forKey:"linePhase")
      }
    }
  }
  
  public override func mouseDragged(with event: NSEvent)
  {
    let location: NSPoint  = self.view.convert(event.locationInWindow, from: nil)
    if let view: RenderTabView = self.view as? RenderTabView
    {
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
        if let startPoint = startPoint
        {
          let path: CGMutablePath  = CGMutablePath()
        
          path.move(to: CGPoint(x: startPoint.x, y: startPoint.y))
          path.addLine(to: CGPoint(x: startPoint.x, y: location.y))
          path.addLine(to: CGPoint(x: location.x, y: location.y))
          path.addLine(to: CGPoint(x: location.x, y: startPoint.y))
          path.closeSubpath()
        
          // set the shape layer's path
          view.shapeLayerNewSelection.path = path
        }
      case .draggedAddToSelection:
        tracking = .draggedAddToSelection
      
        if let startPoint = startPoint
        {
          let path: CGMutablePath  = CGMutablePath()
        
          path.move(to: CGPoint(x: startPoint.x, y: startPoint.y))
          path.addLine(to: CGPoint( x: startPoint.x, y: location.y))
          path.addLine(to: CGPoint(x: location.x, y: location.y))
          path.addLine(to: CGPoint(x: location.x, y: startPoint.y))
          path.closeSubpath()
        
          // set the shape layer's path
          view.shapeLayerAddSelection.path = path
        }
      case .translateSelection:
         if let point = startPoint,
            let pickedDepth = pickedDepth
         {
           shiftSelection(to: SIMD3<Double>(Double(location.x),Double(location.y),0.0), origin: SIMD3<Double>(Double(point.x),Double(point.y),0.0), depth: Double(pickedDepth))
         }
      case .measurement:
        if let _ = startPoint
        {
          // update camera-view at most 10 times per second, autolayout struggles to keep up
          var info: mach_timebase_info_data_t = mach_timebase_info_data_t()
          mach_timebase_info(&info)
          let endTime: UInt64  = mach_absolute_time()
          let time: Double = Double((endTime - startTime) * UInt64(info.numer)) / Double(info.denom) * 0.000000001
          if(time>0.1)
          {
            cameraDidChange()
            startTime = mach_absolute_time()
          }
        }
      case .mouseClickWithoutKeyModifiers:
        if let start = startPoint, !isClick(notDragFrom: start, to: location)
        {
          tracking = .draggedWithoutKeyModifiers
        }
      case .draggedWithoutKeyModifiers:
        if let _ = startPoint
        {
          // update camera-view at most 10 times per second, autolayout struggles to keep up
          var info: mach_timebase_info_data_t = mach_timebase_info_data_t()
          mach_timebase_info(&info)
          let endTime: UInt64  = mach_absolute_time()
          let time: Double = Double((endTime - startTime) * UInt64(info.numer)) / Double(info.denom) * 0.000000001
          if(time>0.1)
          {
            cameraDidChange()
            startTime = mach_absolute_time()
          }
        }
      case .none:
        break
      }
    }
  }
  
  private func renderViewControllerForPicking() -> RenderViewController?
  {
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewItemIndex]
    return tabViewItem.viewController as? RenderViewController
  }
  
  /// Convert a window-space click to a pick from the picking texture.
  func pickPoint(locationInWindow: NSPoint) -> [Int32]
  {
    if let renderController: RenderViewController = renderViewControllerForPicking()
    {
      let pointInMetalView: NSPoint = renderController.view.convert(locationInWindow, from: nil)
      return renderController.pickPoint(pointInMetalView)
    }
    return [0, 0, 0, 0]
  }
  
  func pickPoint(_ pointInTabView: NSPoint) -> [Int32]
  {
    guard let window = view.window else { return [0, 0, 0, 0] }
    return pickPoint(locationInWindow: view.convert(pointInTabView, to: nil))
  }
   
  func pickDepth(locationInWindow: NSPoint) -> Float?
  {
    if let renderController: RenderViewController = renderViewControllerForPicking()
    {
      let pointInMetalView: NSPoint = renderController.view.convert(locationInWindow, from: nil)
      return renderController.pickDepth(pointInMetalView)
    }
    return nil
  }
  
  func pickDepth(_ pointInTabView: NSPoint) -> Float?
  {
    guard let window = view.window else { return nil }
    return pickDepth(locationInWindow: view.convert(pointInTabView, to: nil))
  }
  
  private static let clickDragThresholdSquared: CGFloat = 8.0 * 8.0
  
  private func deviceIndependentModifierFlags(for event: NSEvent) -> NSEvent.ModifierFlags
  {
    return event.modifierFlags.intersection(.deviceIndependentFlagsMask)
  }
  
  private func isClick(notDragFrom start: NSPoint, to end: NSPoint) -> Bool
  {
    let dx = end.x - start.x
    let dy = end.y - start.y
    return dx * dx + dy * dy <= Self.clickDragThresholdSquared
  }
  
  /// For point picks, use the mouse-down location when the gesture is a click (avoids release drift).
  private func pickPointForMouseUp(releasePoint: NSPoint) -> [Int32]
  {
    let pickLocation: NSPoint
    if let start = startPoint, isClick(notDragFrom: start, to: releasePoint)
    {
      pickLocation = start
    }
    else
    {
      pickLocation = releasePoint
    }
    return pickPoint(pickLocation)
  }
  
  override func mouseUp(with theEvent: NSEvent)
  {
    let point: NSPoint = view.convert(theEvent.locationInWindow, from: nil)
    
    if let view: RenderTabView = self.view as? RenderTabView
    {
      switch(tracking)
      {
      case .newSelection, .draggedNewSelection:      // shift-click / small shift-drag treated as click
        view.shapeLayerNewSelection.removeFromSuperlayer()
        if tracking == .newSelection || startPoint.map({ isClick(notDragFrom: $0, to: point) }) == true
        {
          clearSelection()
          if let _: RKRenderDataSource = renderDataSource
          {
            setObjectToSelection(pickPointForMouseUp(releasePoint: point))
          }
        }
        else if let startPoint = startPoint,
                let layer: CALayer = view.layer
        {
          selectInRectangle(NSMakeRect(startPoint.x,startPoint.y,point.x-startPoint.x,point.y-startPoint.y), inViewPort: layer.bounds, byExtendingSelection: false)
        }
      case .addToSelection, .draggedAddToSelection:      // command-click / small command-drag treated as click
        view.shapeLayerAddSelection.removeAnimation(forKey: "linePhase")
        view.shapeLayerAddSelection.removeFromSuperlayer()
        if tracking == .addToSelection || startPoint.map({ isClick(notDragFrom: $0, to: point) }) == true
        {
          if let _: RKRenderDataSource = renderDataSource
          {
            toggleSelection(pickPointForMouseUp(releasePoint: point))
          }
        }
        else if let startPoint = startPoint,
                let layer: CALayer = view.layer
        {
          selectInRectangle(NSMakeRect(startPoint.x,startPoint.y,point.x-startPoint.x,point.y-startPoint.y), inViewPort: layer.bounds, byExtendingSelection: true)
        }
      case .translateSelection:      // option-command-click toggles secondary-structure segment; option-command-drag translates
        if let _: RKRenderDataSource = renderDataSource
        {
          let pick: [Int32] = pickPointForMouseUp(releasePoint: point)
          if pick[0] == ProteinRibbonSegmentSupport.ribbonPickObjectType,
             startPoint.map({ isClick(notDragFrom: $0, to: point) }) == true
          {
            toggleRibbonSecondaryStructureSegmentSelection(pick)
          }
          else if let startPoint = startPoint,
                  let pickedDepth = pickedDepth
          {
            finalizeShiftSelection(to: SIMD3<Double>(Double(point.x), Double(point.y), 0.0), origin: SIMD3<Double>(Double(startPoint.x), Double(startPoint.y), 0.0), depth: Double(pickedDepth))
          }
        }
      case .measurement:      // option-click / option-drag
        if let _: RKRenderDataSource = renderDataSource
        {
          let pick: [Int32] = pickPointForMouseUp(releasePoint: point)
          if pick[0] == ProteinRibbonSegmentSupport.ribbonPickObjectType,
             startPoint.map({ isClick(notDragFrom: $0, to: point) }) == true
          {
            setObjectToSelection(pick)
          }
          else if (pick[0] == 1)
          {
            addAtomToMeasurement(pick)
          }
          else
          {
            clearMeasurement()
          }
        }
      case .mouseClickWithoutKeyModifiers:
        setObjectToSelection(pickPointForMouseUp(releasePoint: point))
      case .draggedWithoutKeyModifiers, .none:
        break
      }
    
      startPoint = nil
      tracking = .none
      ribbonPickSelectsSegment = false
      cameraDidChange()
    }
    
  }
  
  var timer: DispatchSourceTimer?
  var timerRunning: Bool = false
  
  let timerQueue = DispatchQueue(label: "nl.darkwing.rendertabviewcontroller.timer", attributes: .concurrent)
  
  private func startTimer()
  {
    timer?.cancel()        // cancel previous timer if any
    
    timer = DispatchSource.makeTimerSource(queue: timerQueue)
        
    timer?.schedule(deadline: .now() + 0.1)
    
    timer?.setEventHandler { [weak self] in
      DispatchQueue.main.async(execute: {
        
        if let strongSelf = self
        {
          if (strongSelf.timerRunning)
          {
            strongSelf.timer?.cancel()
            strongSelf.timerRunning = false
            strongSelf.cameraDidChange()
          }
        }
      })
    }
    
    timer?.resume()
  }
  
  override public func scrollWheel(with theEvent: NSEvent)
  {
    if (!timerRunning)
    {
      self.startTimer()
      
      timerRunning = true
    }
    
    super.scrollWheel(with: theEvent)
  }
  
  @IBAction func deleteSelectedAtoms(_ sender: NSButton)
  {
    self.deleteSelection()
  }
  
  // MARK: Drag selection operations
  // =====================================================================
  
  
  func shiftSelection(to: SIMD3<Double>, origin: SIMD3<Double>, depth: Double)
   {
     if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
        let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
        let camera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
     {
       for i in 0..<crystalProjectData.renderStructures.count
       {
         if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure
         {
           let modelMatrix: double4x4 =  double4x4(transformation: double4x4(simd_quatd: structure.orientation), aroundPoint: structure.cell.boundingBox.center)

           let shift: SIMD3<Double> = camera.myGluUnProject(SIMD3<Double>(x: to.x, y: to.y, z: depth), modelMatrix: modelMatrix,  inViewPort: self.view.bounds) - camera.myGluUnProject(SIMD3<Double>(x: origin.x, y: origin.y, z: depth), modelMatrix: modelMatrix, inViewPort: self.view.bounds)
           
           structure.translateSelection(by: shift)
         }
         
       }
       self.reloadRenderDataSelectedAtoms()
     }
   }
   
   func finalizeShiftSelection(to: SIMD3<Double>, origin: SIMD3<Double>, depth: Double)
   {
     if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
        let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
        let camera = proxyProject.representedObject.loadedProjectStructureNode?.renderCamera
     {
       for i in 0..<crystalProjectData.renderStructures.count
       {
         if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure
         {
           let modelMatrix: double4x4 =  double4x4(transformation: double4x4(simd_quatd: structure.orientation), aroundPoint: structure.cell.boundingBox.center)
           
           let shift: SIMD3<Double> = camera.myGluUnProject(SIMD3<Double>(x: to.x, y: to.y, z: depth), modelMatrix: modelMatrix, inViewPort: self.view.bounds) - camera.myGluUnProject(SIMD3<Double>(x: origin.x, y: origin.y, z: depth), modelMatrix: modelMatrix, inViewPort: self.view.bounds)
           
           let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
           self.setTranslatedPositions(structure: structure, atoms: asymmetricAtoms, by: shift)
         }
       }
     }
   }
   
  
  // MARK: translation Cartesian
  // =====================================================================
  
  func updatePositions(structure: Structure, atoms: [SKAsymmetricAtom], newpositions: [SIMD3<Double>], oldpositions: [SIMD3<Double>], newbonds: [SKBondNode], newBondSelection: IndexSet, oldbonds: [SKBondNode], oldBondSelection: IndexSet)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      project.undoManager.registerUndo(withTarget: self, handler: {
        $0.updatePositions(structure: structure, atoms: atoms, newpositions: oldpositions, oldpositions: newpositions, newbonds: oldbonds, newBondSelection: oldBondSelection, oldbonds: newbonds, oldBondSelection: newBondSelection)
      })
      project.undoManager.setActionName(NSLocalizedString("Change Positions", comment: ""))
      
      for i in 0..<atoms.count
      {
        atoms[i].position = newpositions[i]
        atoms[i].displacement =  SIMD3<Double>(0.0,0.0,0.0)
        structure.expandSymmetry(asymmetricAtom: atoms[i])
      }
      structure.atomTreeController.tag()
      
      structure.bondSetController.replaceBonds(atoms: atoms, bonds: newbonds)
      structure.bondSetController.selectedObjects = newBondSelection
      structure.bondSetController.tag()
      
      structure.reComputeBoundingBox()
      
      self.invalidateIsosurface(cachedIsosurfaces: [structure])
      self.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      
      self.reloadData()
      self.redraw()
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
    }
  }
  
  func setTranslatedPositions(structure: Structure, atoms: [SKAsymmetricAtom], by translation: SIMD3<Double>)
  {
    let oldbonds: [SKBondNode] = structure.bondSetController.bonds.filter{(atoms.contains($0.atom1.asymmetricParentAtom) || atoms.contains($0.atom2.asymmetricParentAtom))}
    let oldBondSelection: IndexSet = structure.bondSetController.selectedObjects
    let oldpositions: [SIMD3<Double>] = atoms.map{$0.position}
    
    let newpositions: [SIMD3<Double>] =  structure.translatedPositionsSelectionCartesian(atoms: atoms, by: translation)
    
    // side-effect: Set already the positions to compute the new bonds. These positions will be overwritten anyway in 'updatePositions'.
    for i in 0..<atoms.count
    {
      atoms[i].position = newpositions[i]
      atoms[i].displacement =  SIMD3<Double>(0.0,0.0,0.0)
      structure.expandSymmetry(asymmetricAtom: atoms[i])
    }
    
    let newbonds: [SKBondNode] = structure.bonds(subset: atoms)
    
    let newBondSelection: IndexSet = structure.bondSetController.selectedAsymmetricBonds(atoms: atoms, bonds: newbonds)
        
    self.updatePositions(structure: structure, atoms: atoms, newpositions: newpositions, oldpositions: oldpositions, newbonds: newbonds, newBondSelection: newBondSelection, oldbonds: oldbonds, oldBondSelection: oldBondSelection)
  }
  
  
  
  @IBAction func translateSelectedAtomsCartesianPlusX(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
       let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
           !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(0.1, 0.0, 0.0)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedPositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
      }
    }
  }
  
  @IBAction func translateSelectedAtomsCartesianMinusX(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(-0.1, 0.0, 0.0)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedPositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
      }
    }
  }
  
  @IBAction func translateSelectedAtomsCartesianPlusY(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(0.0, 0.1, 0.0)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedPositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
        
      }
    }
  }
  
  @IBAction func translateSelectedAtomsCartesianMinusY(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(0.0, -0.1, 0.0)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedPositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
      }
    }
  }
  
  @IBAction func translateSelectedAtomsCartesianPlusZ(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.1)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedPositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
        
      }
    }
  }
  
  @IBAction func translateSelectedAtomsCartesianMinusZ(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, -0.1)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedPositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
      }
    }
  }
  
  // MARK: translation molecular frame
  // =====================================================================
  
  func setTranslatedBodyFramePositions(structure: Structure, atoms: [SKAsymmetricAtom], by translation: SIMD3<Double>)
  {
    let oldbonds: [SKBondNode] = structure.bondSetController.bonds.filter{(atoms.contains($0.atom1.asymmetricParentAtom) || atoms.contains($0.atom2.asymmetricParentAtom))}
    let oldBondSelection: IndexSet = structure.bondSetController.selectedObjects
    let oldpositions: [SIMD3<Double>] = atoms.map{$0.position}
    
    let newpositions: [SIMD3<Double>] =  structure.translatedBodyFramePositionsSelectionCartesian(atoms: atoms, by: translation)
    
    // side-effect: Set already the positions to compute the new bonds. These positions will be overwritten anyway in 'updatePositions'.
    for i in 0..<atoms.count
    {
      atoms[i].position = newpositions[i]
      atoms[i].displacement =  SIMD3<Double>(0.0,0.0,0.0)
      structure.expandSymmetry(asymmetricAtom: atoms[i])
    }
    
    let newbonds: [SKBondNode] = structure.bonds(subset: atoms)
    
    let newBondSelection: IndexSet = structure.bondSetController.selectedAsymmetricBonds(atoms: atoms, bonds: newbonds)
    
    self.updatePositions(structure: structure, atoms: atoms, newpositions: newpositions, oldpositions: oldpositions, newbonds: newbonds, newBondSelection: newBondSelection, oldbonds: oldbonds, oldBondSelection: oldBondSelection)
  }
  
  @IBAction func translateSelectedAtomsBodyFramePlusX(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(0.1, 0.0, 0.0)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
        
      }
    }
  }
  
  @IBAction func translateSelectedAtomsBodyFrameMinusX(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(-0.1, 0.0, 0.0)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
      }
    }
  }
  
  @IBAction func translateSelectedAtomsBodyFramePlusY(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(0.0, 0.1, 0.0)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
        
      }
    }
  }
  
  @IBAction func translateSelectedAtomsBodyFrameMinusY(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(0.0, -0.1, 0.0)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
      }
    }
  }
  
  @IBAction func translateSelectedAtomsBodyFramePlusZ(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.1)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
        
      }
    }
  }
  
  @IBAction func translateSelectedAtomsBodyFrameMinusZ(_ sender: NSButton)
  {
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let shift: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, -0.1)
          
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setTranslatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: shift)
        }
      }
    }
  }
  
  // MARK: rotation Cartesian
  // =====================================================================
  
  func setRotatedPositions(structure: Structure, atoms: [SKAsymmetricAtom], by rotation: simd_quatd)
  {
    let oldbonds: [SKBondNode] = structure.bondSetController.bonds.filter{(atoms.contains($0.atom1.asymmetricParentAtom) || atoms.contains($0.atom2.asymmetricParentAtom))}
    let oldBondSelection: IndexSet = structure.bondSetController.selectedObjects
    let oldpositions: [SIMD3<Double>] = atoms.map{$0.position}
    
    let newpositions: [SIMD3<Double>] =  structure.rotatedPositionsSelectionCartesian(atoms: atoms, by: rotation)
    
    // side-effect: Set already the positions to compute the new bonds. These positions will be overwritten anyway in 'updatePositions'.
    for i in 0..<atoms.count
    {
      atoms[i].position = newpositions[i]
      atoms[i].displacement =  SIMD3<Double>(0.0,0.0,0.0)
      structure.expandSymmetry(asymmetricAtom: atoms[i])
    }
    
    let newbonds: [SKBondNode] = structure.bonds(subset: atoms)
    let newBondSelection: IndexSet = structure.bondSetController.selectedAsymmetricBonds(atoms: atoms, bonds: newbonds)
    
    self.updatePositions(structure: structure, atoms: atoms, newpositions: newpositions, oldpositions: oldpositions, newbonds: newbonds, newBondSelection: newBondSelection, oldbonds: oldbonds, oldBondSelection: oldBondSelection)
  }
  
  @IBAction func rotateSelectedAtomsCartesianPlusX(_ sender: NSButton)
  {
    let theta: Double = 2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(1.0,0.0,0.0))
    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
           let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
           setRotatedPositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  @IBAction func rotateSelectedAtomsCartesianMinusX(_ sender: NSButton)
  {
    let theta: Double = -2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(1.0,0.0,0.0))
   
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedPositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  @IBAction func rotateSelectedAtomsCartesianPlusY(_ sender: NSButton)
  {
    let theta: Double = 2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(0.0,1.0,0.0))
    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedPositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  @IBAction func rotateSelectedAtomsCartesianMinusY(_ sender: NSButton)
  {
    let theta: Double = -2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(0.0,1.0,0.0))
    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedPositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  @IBAction func rotateSelectedAtomsCartesianPlusZ(_ sender: NSButton)
  {
    let theta: Double = 2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(0.0,0.0,1.0))
    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedPositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  @IBAction func rotateSelectedAtomsCartesianMinusZ(_ sender: NSButton)
  {
    let theta: Double = -2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(0.0,0.0,1.0))
    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedPositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  // MARK: rotation molecular frame
  // =====================================================================
  
  func setRotatedBodyFramePositions(structure: Structure, atoms: [SKAsymmetricAtom], by rotation: simd_quatd)
  {
    let oldbonds: [SKBondNode] = structure.bondSetController.bonds.filter{(atoms.contains($0.atom1.asymmetricParentAtom) || atoms.contains($0.atom2.asymmetricParentAtom))}
    let oldBondSelection: IndexSet = structure.bondSetController.selectedObjects
    let oldpositions: [SIMD3<Double>] = atoms.map{$0.position}
    
    let newpositions: [SIMD3<Double>] =  structure.rotatedBodyFramePositionsSelectionCartesian(atoms: atoms, by: rotation)
    
    // side-effect: Set already the positions to compute the new bonds. These positions will be overwritten anyway in 'updatePositions'.
    for i in 0..<atoms.count
    {
      atoms[i].position = newpositions[i]
      atoms[i].displacement =  SIMD3<Double>(0.0,0.0,0.0)
      structure.expandSymmetry(asymmetricAtom: atoms[i])
    }
    
    let newbonds: [SKBondNode] = structure.bonds(subset: atoms)
    let newBondSelection: IndexSet = structure.bondSetController.selectedAsymmetricBonds(atoms: atoms, bonds: newbonds)
    
    self.updatePositions(structure: structure, atoms: atoms, newpositions: newpositions, oldpositions: oldpositions, newbonds: newbonds, newBondSelection: newBondSelection,  oldbonds: oldbonds, oldBondSelection: oldBondSelection)
  }
  
  @IBAction func rotateSelectedAtomsBodyFramePlusX(_ sender: NSButton)
  {
    let theta: Double = 2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(1.0,0.0,0.0))
    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  @IBAction func rotateSelectedAtomsBodyFrameMinusX(_ sender: NSButton)
  {
    let theta: Double = -2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(1.0,0.0,0.0))

    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  @IBAction func rotateSelectedAtomsBodyFramePlusY(_ sender: NSButton)
  {
    let theta: Double = 2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(0.0,1.0,0.0))
    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  @IBAction func rotateSelectedAtomsBodyFrameMinusY(_ sender: NSButton)
  {
    let theta: Double = -2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(0.0,1.0,0.0))
    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  @IBAction func rotateSelectedAtomsBodyFramePlusZ(_ sender: NSButton)
  {
    let theta: Double = 2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(0.0,0.0,1.0))
    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  @IBAction func rotateSelectedAtomsInertiaMinusZ(_ sender: NSButton)
  {
    let theta: Double = -2.5 * Double.pi/180.0
    let quaternion: simd_quatd = simd_quatd(angle: theta, axis: SIMD3<Double>(0.0,0.0,1.0))
    
    if let crystalProjectData: RKRenderDataSource = self.renderDataSource,
      let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      for i in 0..<crystalProjectData.renderStructures.count
      {
        if let structure: Structure = crystalProjectData.renderStructures[i] as? Structure,
          !structure.atomTreeController.selectedTreeNodes.isEmpty
        {
          let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.selectedTreeNodes.map{$0.representedObject}
          setRotatedBodyFramePositions(structure: structure, atoms: asymmetricAtoms, by: quaternion)
        }
      }
    }
  }
  
  // MARK: Export picture or movie
  // =====================================================================
  
  var printingPicture: Data?
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderViewController: RenderViewController = tabViewItem.viewController as? RenderViewController,
       let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode
    {
      let size: NSSize = NSMakeSize(2048.0,CGFloat(rint(2048.0/aspectRatioValue)))
      if let imageData: Data = renderViewController.makePicture(size: size, camera: project.renderCamera, imageQuality: project.renderImageQuality)
      {
        return imageData
      }
    }
    return nil
  }
  
  func thumbnail(size: NSSize, camera: RKCamera) -> Data?
  {
    let selectedTabViewIndex: Int = self.selectedTabViewItemIndex
    let tabViewItem: NSTabViewItem = self.tabViewItems[selectedTabViewIndex]
    if let renderViewController: RenderViewController = tabViewItem.viewController as? RenderViewController
    {
      return renderViewController.makeThumbnail(size: size, camera: camera)
    }
    return nil
  }
    

  func makePicture()
  {
    if let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode
    {
      let size: NSSize = NSMakeSize(CGFloat(project.renderImageNumberOfPixels),CGFloat(rint(Double(project.renderImageNumberOfPixels)/aspectRatioValue)))

      let savePanel: NSSavePanel = NSSavePanel()
      savePanel.nameFieldStringValue = "picture.tiff"
      savePanel.canSelectHiddenExtension = true
      savePanel.allowedFileTypes = ["tiff"]
      
      let exportPictureAccessoryViewController: ExportPictureAccessoryViewController = ExportPictureAccessoryViewController(nibName: "ExportPictureAccessoryViewController", bundle: Bundle.main)
      
      savePanel.accessoryView = exportPictureAccessoryViewController.view
    
      savePanel.beginSheetModal(for: self.view.window!, completionHandler: { (result) -> Void in
        if result == NSApplication.ModalResponse.OK
        {
          let connection = NSXPCConnection(serviceName: "nl.darkwing.iRASPA.PictureCreationService")
          connection.remoteObjectInterface = NSXPCInterface(with: PictureCreationProtocol.self)
          connection.resume()

          let service = connection.remoteObjectProxyWithErrorHandler { error in
              LogQueue.shared.error(destination: nil, message: "Picture creation service failed: \(error)")
          } as? PictureCreationProtocol
          
          if let camera = project.renderCamera,
             let url = savePanel.url
          {
            LogQueue.shared.info(destination: nil, message: "Requesting a \(Int(size.width))x\(Int(size.height)) picture from the picture creation service using \(project.pictureRenderMode == .rayTracing ? "path tracing with \(project.picturePathTracerSettings.sampleCount) samples per pixel" : "rasterization")")

            service?.makePicture(project: project, camera: camera, size: size) { imageData, diagnostic in
              DispatchQueue.main.async(execute: {
                LogQueue.shared.info(destination: nil, message: "Picture creation service: \(diagnostic)")
                try? imageData.write(to: url, options: [Data.WritingOptions.atomic])
              })
            }
          }
        }
      })
    }
  }
  
  func makeMovie()
  {
    if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
    {
      let savePanel: NSSavePanel = NSSavePanel()
      savePanel.nameFieldStringValue = "movie.mp4"
      savePanel.canSelectHiddenExtension = true
      savePanel.allowedFileTypes = ["mp4"]
      
      let exportPictureAccessoryViewController: ExportPictureAccessoryViewController = ExportPictureAccessoryViewController(nibName: "ExportPictureAccessoryViewController", bundle: Bundle.main)
      
      savePanel.accessoryView = exportPictureAccessoryViewController.view
    
      savePanel.beginSheetModal(for: self.view.window!, completionHandler: { (result) -> Void in
        if result == NSApplication.ModalResponse.OK
        {
          let connection = NSXPCConnection(serviceName: "nl.darkwing.iRASPA.MovieCreationService")
          connection.remoteObjectInterface = NSXPCInterface(with: MovieCreationProtocol.self)
          connection.resume()

          let service = connection.remoteObjectProxyWithErrorHandler { error in
              print("Received error:", error)
          } as? MovieCreationProtocol
          
          let ratio: Double = self.aspectRatioValue
          let size: NSSize = NSSize(width: Int(project.renderImageNumberOfPixels),
                                    height: Int(0.5 + Double(project.renderImageNumberOfPixels)/ratio))
          
          if let camera = project.renderCamera,
             let url = savePanel.url
          {
            service?.makeVideo(project: project, camera: camera, size: size) { movieURL in
              DispatchQueue.main.async(execute: {
                try? FileManager.default.removeItem(at: url)
                try! FileManager.default.moveItem(at: movieURL, to: url)
              })
            }
          }
        }
      })
    }
  }
  
  // MARK: Export to structure formats
  // =====================================================================
  
  @IBAction func exportToPDB(_ sender: NSMenuItem)
   {
     if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
     {
       let savePanel: NSSavePanel = NSSavePanel()
       savePanel.nameFieldStringValue = "\(project.displayName)-pdbs"
       savePanel.canSelectHiddenExtension = true
       
       let attributedString: NSAttributedString = NSAttributedString(string: "Note: Precision was lost when converting to PDB-format.")
       let accessoryView: NSView = NSView(frame: NSMakeRect(0.0, 0.0, 400, 20.0))
       let textView: NSTextView = NSTextView(frame: NSMakeRect(0.0, 2.0, 400, 16.0))
       textView.drawsBackground = false
       textView.isEditable = false
       textView.textStorage?.setAttributedString(attributedString)
       accessoryView.addSubview(textView)
       savePanel.accessoryView = textView
       
       
       savePanel.beginSheetModal(for: self.view.window!, completionHandler: { (result) -> Void in
         if result == NSApplication.ModalResponse.OK
         {
           if let url = savePanel.url
           {
             do
             {
               let fileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
               var usedFileNames: [String: (sceneId: Int, fileWrapper: FileWrapper)] = [:]
               let scenes: [Scene] = project.sceneList.scenes
               for (i,scene) in scenes.enumerated()
               {
                 var proposedFileName: String = scene.displayName
                 if let nameCollision = usedFileNames[proposedFileName.lowercased()]
                 {
                   let nameCollisionFileWrapper = nameCollision.fileWrapper
                   fileWrapper.removeFileWrapper(nameCollisionFileWrapper)
                   nameCollisionFileWrapper.preferredFilename = proposedFileName + "-\(nameCollision.sceneId)"
                   fileWrapper.addFileWrapper(nameCollisionFileWrapper)
                   proposedFileName += "-\(i)"
                 }
                 
                 let subDirectoryFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
                 subDirectoryFileWrapper.preferredFilename = proposedFileName
                 fileWrapper.addFileWrapper(subDirectoryFileWrapper)
                 usedFileNames[proposedFileName.lowercased()] = (i, subDirectoryFileWrapper)
                 
                 var atomData: [[(spaceGroupHallNumber: Int?, cell: SKCell?, atoms: [SKAsymmetricAtom])]] = []
                 for movie in scene.movies
                 {
                   var tempData: [(spaceGroupHallNumber: Int?, cell: SKCell?, atoms: [SKAsymmetricAtom])] = []
                   for structure in movie.allObjects
                   {
                     if let structure = structure as? Structure
                     {
                       let state: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController) = structure.superCell
                       
                       let exportAtoms: [SKAsymmetricAtom] = state.atoms.flattenedLeafNodes().compactMap{$0.representedObject}.compactMap({ (atomModel) -> SKAsymmetricAtom? in
                         let atom = atomModel
                         atom.position = structure.absoluteCartesianModelPosition(for: atomModel.position, replicaPosition: SIMD3<Int32>())
                         return atom
                       })
                       let exportCell: SKCell? = structure.periodic ? structure.cell : nil
                       
                       tempData.append((spaceGroupHallNumber: 1, cell: exportCell, atoms: exportAtoms))
                     }
                   }
                   atomData.append(tempData)
                 }
                 
                 let string = SKPDBWriter.shared.string(displayName: scene.displayName, movies: atomData, origin: SIMD3<Double>(0,0,0))
                 
                 if let data = string.data(using: .ascii)
                 {
                   let wrapper: FileWrapper = FileWrapper(regularFileWithContents: data)
                   wrapper.preferredFilename = scene.displayName + ".pdb"
                   subDirectoryFileWrapper.addFileWrapper(wrapper)
                 }
               }
       
               try fileWrapper.write(to: url, options: FileWrapper.WritingOptions.atomic, originalContentsURL: nil)
             }
             catch
             {
               
             }
           }
         }
       })
     }
   }
   
   @IBAction func exportToMMCIF(_ sender: NSMenuItem)
   {
     if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
     {
       let savePanel: NSSavePanel = NSSavePanel()
       savePanel.nameFieldStringValue = "\(project.displayName)-mmcifs"
       savePanel.canSelectHiddenExtension = true
       
       
       savePanel.beginSheetModal(for: self.view.window!, completionHandler: { (result) -> Void in
         if result == NSApplication.ModalResponse.OK
         {
           if let url = savePanel.url
           {
             do
             {
               let mainFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
               let scenes: [Scene] = project.sceneList.scenes
               
               var usedSceneFileNames: [String: (sceneId: Int, fileWrapper: FileWrapper)] = [:]
               for (i,scene) in scenes.enumerated()
               {
                 var proposedSceneFileName: String = scene.displayName
                 if let nameCollision = usedSceneFileNames[proposedSceneFileName.lowercased()]
                 {
                   let nameCollisionFileWrapper = nameCollision.fileWrapper
                   mainFileWrapper.removeFileWrapper(nameCollisionFileWrapper)
                   nameCollisionFileWrapper.preferredFilename = proposedSceneFileName + "-\(nameCollision.sceneId)"
                   mainFileWrapper.addFileWrapper(nameCollisionFileWrapper)
                   proposedSceneFileName += "-\(i)"
                 }
                 
                 let sceneFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
                 sceneFileWrapper.preferredFilename = proposedSceneFileName
                 mainFileWrapper.addFileWrapper(sceneFileWrapper)
                 usedSceneFileNames[proposedSceneFileName.lowercased()] = (i, sceneFileWrapper)
                 
                 var usedMovieFileNames: [String: (movieId: Int, fileWrapper: FileWrapper)] = [:]
                 for (j,movie) in scene.movies.enumerated()
                 {
                   var proposedMovieFileName: String = movie.displayName
                   if let nameCollision = usedMovieFileNames[proposedMovieFileName.lowercased()]
                   {
                     let nameCollisionFileWrapper = nameCollision.fileWrapper
                     sceneFileWrapper.removeFileWrapper(nameCollisionFileWrapper)
                     nameCollisionFileWrapper.preferredFilename = proposedMovieFileName + "-\(nameCollision.movieId)"
                     sceneFileWrapper.addFileWrapper(nameCollisionFileWrapper)
                     proposedMovieFileName += "-\(j)"
                   }
                   
                   let movieFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
                   movieFileWrapper.preferredFilename = proposedMovieFileName
                   sceneFileWrapper.addFileWrapper(movieFileWrapper)
                   usedMovieFileNames[proposedMovieFileName.lowercased()] = (j, movieFileWrapper)
                   
                   for (k,iRASPAstructure) in movie.frames.enumerated()
                   {
                     let structure: Object = iRASPAstructure.object
                     let atoms: [SKAsymmetricAtom] = (structure as? AtomViewer)?.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject} ?? []
                     
                     let stringData: String
                     switch(structure)
                     {
                     case let crystal as Crystal:
                       stringData = SKmmCIFWriter.shared.string(displayName: crystal.displayName, spaceGroupHallNumber: crystal.spaceGroupHallNumber, cell: crystal.cell, atoms: atoms, atomsAreFractional: true, exportFractional: false, withProteinInfo: false, origin: SIMD3<Double>(0,0,0))
                     case let proteinCrystal as ProteinCrystal:
                       stringData = SKmmCIFWriter.shared.string(displayName: proteinCrystal.displayName, spaceGroupHallNumber: proteinCrystal.spaceGroupHallNumber, cell: proteinCrystal.cell, atoms: atoms, atomsAreFractional: false, exportFractional: false, withProteinInfo: true, origin: SIMD3<Double>(0,0,0))
                     case let molecularCrystal as MolecularCrystal:
                       stringData = SKmmCIFWriter.shared.string(displayName: molecularCrystal.displayName, spaceGroupHallNumber: molecularCrystal.spaceGroupHallNumber, cell: molecularCrystal.cell, atoms: atoms, atomsAreFractional: false, exportFractional: false, withProteinInfo: false, origin: SIMD3<Double>(0,0,0))
                     case let protein as Protein:
                       let boundingBox = protein.cell.boundingBox
                       stringData = SKmmCIFWriter.shared.string(displayName: protein.displayName, spaceGroupHallNumber: protein.spaceGroupHallNumber, cell: SKCell(boundingBox: boundingBox), atoms: atoms, atomsAreFractional: false, exportFractional: false, withProteinInfo: true, origin: boundingBox.minimum)
                     case let molecule as Molecule:
                       let boundingBox = molecule.cell.boundingBox
                       stringData = SKmmCIFWriter.shared.string(displayName: molecule.displayName, spaceGroupHallNumber: molecule.spaceGroupHallNumber, cell: SKCell(boundingBox: boundingBox), atoms: atoms, atomsAreFractional: false, exportFractional: false, withProteinInfo: false, origin: boundingBox.minimum)
                     default:
                       stringData = ""
                       break
                     }
                       
                     if let data = stringData.data(using: .ascii)
                     {
                       let wrapper: FileWrapper = FileWrapper(regularFileWithContents: data)
                       wrapper.preferredFilename = "frame" + "-\(k)" + ".cif"
                       movieFileWrapper.addFileWrapper(wrapper)
                     }
                   }
                 }
               }
               
               try mainFileWrapper.write(to: url, options: FileWrapper.WritingOptions.atomic, originalContentsURL: nil)
             }
             catch
             {
               
             }
           }
         }
       })
     }
   }
   
   @IBAction func exportToCIF(_ sender: NSMenuItem)
   {
     if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
     {
       let savePanel: NSSavePanel = NSSavePanel()
       savePanel.nameFieldStringValue = "\(project.displayName)-cifs"
       savePanel.canSelectHiddenExtension = true
       
       
       savePanel.beginSheetModal(for: self.view.window!, completionHandler: { (result) -> Void in
         if result == NSApplication.ModalResponse.OK
         {
           if let url = savePanel.url
           {
             do
             {
               let mainFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
               let scenes: [Scene] = project.sceneList.scenes
               
               var usedSceneFileNames: [String: (sceneId: Int, fileWrapper: FileWrapper)] = [:]
               for (i,scene) in scenes.enumerated()
               {
                 var proposedSceneFileName: String = scene.displayName
                 if let nameCollision = usedSceneFileNames[proposedSceneFileName.lowercased()]
                 {
                   let nameCollisionFileWrapper = nameCollision.fileWrapper
                   mainFileWrapper.removeFileWrapper(nameCollisionFileWrapper)
                   nameCollisionFileWrapper.preferredFilename = proposedSceneFileName + "-\(nameCollision.sceneId)"
                   mainFileWrapper.addFileWrapper(nameCollisionFileWrapper)
                   proposedSceneFileName += "-\(i)"
                 }
                 
                 let sceneFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
                 sceneFileWrapper.preferredFilename = proposedSceneFileName
                 mainFileWrapper.addFileWrapper(sceneFileWrapper)
                 usedSceneFileNames[proposedSceneFileName.lowercased()] = (i, sceneFileWrapper)
                 
                 var usedMovieFileNames: [String: (movieId: Int, fileWrapper: FileWrapper)] = [:]
                 for (j,movie) in scene.movies.enumerated()
                 {
                   var proposedMovieFileName: String = movie.displayName
                   if let nameCollision = usedMovieFileNames[proposedMovieFileName.lowercased()]
                   {
                     let nameCollisionFileWrapper = nameCollision.fileWrapper
                     sceneFileWrapper.removeFileWrapper(nameCollisionFileWrapper)
                     nameCollisionFileWrapper.preferredFilename = proposedMovieFileName + "-\(nameCollision.movieId)"
                     sceneFileWrapper.addFileWrapper(nameCollisionFileWrapper)
                     proposedMovieFileName += "-\(j)"
                   }
                   
                   let movieFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
                   movieFileWrapper.preferredFilename = proposedMovieFileName
                   sceneFileWrapper.addFileWrapper(movieFileWrapper)
                   usedMovieFileNames[proposedMovieFileName.lowercased()] = (j, movieFileWrapper)
                   
                   for (k,iRASPAstructure) in movie.frames.enumerated()
                   {
                     let structure = iRASPAstructure.object
                     
                     let atoms: [SKAsymmetricAtom] = (structure as? AtomViewer)?.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject} ?? []
                     
                     let stringData: String
                     switch(structure)
                     {
                     case let crystal as Crystal:
                       stringData = SKCIFWriter.shared.string(displayName: crystal.displayName, spaceGroupHallNumber: crystal.spaceGroupHallNumber, cell: crystal.cell, atoms: atoms, exportFractional: true, origin: SIMD3<Double>(0,0,0))
                     case let proteinCrystal as ProteinCrystal:
                       stringData = SKCIFWriter.shared.string(displayName: proteinCrystal.displayName, spaceGroupHallNumber: proteinCrystal.spaceGroupHallNumber, cell: proteinCrystal.cell, atoms: atoms, exportFractional: false, origin: SIMD3<Double>(0,0,0))
                     case let molecularCrystal as MolecularCrystal:
                       stringData = SKCIFWriter.shared.string(displayName: molecularCrystal.displayName, spaceGroupHallNumber: molecularCrystal.spaceGroupHallNumber, cell: molecularCrystal.cell, atoms: atoms, exportFractional: false, origin: SIMD3<Double>(0,0,0))
                     case let protein as Protein:
                       let boundingBox = protein.cell.boundingBox
                       stringData = SKCIFWriter.shared.string(displayName: protein.displayName, spaceGroupHallNumber: protein.spaceGroupHallNumber, cell: SKCell(boundingBox: boundingBox), atoms: atoms, exportFractional: false, origin: boundingBox.minimum)
                     case let molecule as Molecule:
                       let boundingBox = molecule.cell.boundingBox
                       stringData = SKCIFWriter.shared.string(displayName: molecule.displayName, spaceGroupHallNumber: molecule.spaceGroupHallNumber, cell: SKCell(boundingBox: boundingBox), atoms: atoms, exportFractional: false, origin: boundingBox.minimum)
                     default:
                       stringData = ""
                       break
                     }
                     
                     if let data = stringData.data(using: .ascii)
                     {
                       let wrapper: FileWrapper = FileWrapper(regularFileWithContents: data)
                       wrapper.preferredFilename = "frame" + "-\(k)" + ".cif"
                       movieFileWrapper.addFileWrapper(wrapper)
                     }
                   }
                 }
               }
               
               try mainFileWrapper.write(to: url, options: FileWrapper.WritingOptions.atomic, originalContentsURL: nil)
             }
             catch
             {
               
             }
           }
         }
       })
     }
   }
   
   
   
   @IBAction func exportToXYZ(_ sender: NSMenuItem)
   {
     if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
     {
       let savePanel: NSSavePanel = NSSavePanel()
       savePanel.nameFieldStringValue = "\(project.displayName)-xyzs"
       savePanel.canSelectHiddenExtension = true
       
       let attributedString: NSAttributedString = NSAttributedString(string: "Note: Any information on the unit-cell is lost.")
       let accessoryView: NSView = NSView(frame: NSMakeRect(0.0, 0.0, 400, 20.0))
       let textView: NSTextView = NSTextView(frame: NSMakeRect(0.0, 2.0, 400, 16.0))
       textView.drawsBackground = false
       textView.isEditable = false
       textView.textStorage?.setAttributedString(attributedString)
       accessoryView.addSubview(textView)
       savePanel.accessoryView = textView
       
       savePanel.beginSheetModal(for: self.view.window!, completionHandler: { (result) -> Void in
         if result == NSApplication.ModalResponse.OK
         {
           if let url = savePanel.url
           {
             do
             {
               let mainFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
               let scenes: [Scene] = project.sceneList.scenes
               
               var usedSceneFileNames: [String: (sceneId: Int, fileWrapper: FileWrapper)] = [:]
               for (i,scene) in scenes.enumerated()
               {
                 var proposedSceneFileName: String = scene.displayName
                 if let nameCollision = usedSceneFileNames[proposedSceneFileName.lowercased()]
                 {
                   let nameCollisionFileWrapper = nameCollision.fileWrapper
                   mainFileWrapper.removeFileWrapper(nameCollisionFileWrapper)
                   nameCollisionFileWrapper.preferredFilename = proposedSceneFileName + "-\(nameCollision.sceneId)"
                   mainFileWrapper.addFileWrapper(nameCollisionFileWrapper)
                   proposedSceneFileName += "-\(i)"
                 }
                 
                 let sceneFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
                 sceneFileWrapper.preferredFilename = proposedSceneFileName
                 mainFileWrapper.addFileWrapper(sceneFileWrapper)
                 usedSceneFileNames[proposedSceneFileName.lowercased()] = (i, sceneFileWrapper)
                 
                 var usedMovieFileNames: [String: (movieId: Int, fileWrapper: FileWrapper)] = [:]
                 for (j,movie) in scene.movies.enumerated()
                 {
                   var proposedMovieFileName: String = movie.displayName
                   if let nameCollision = usedMovieFileNames[proposedMovieFileName.lowercased()]
                   {
                     let nameCollisionFileWrapper = nameCollision.fileWrapper
                     sceneFileWrapper.removeFileWrapper(nameCollisionFileWrapper)
                     nameCollisionFileWrapper.preferredFilename = proposedMovieFileName + "-\(nameCollision.movieId)"
                     sceneFileWrapper.addFileWrapper(nameCollisionFileWrapper)
                     proposedMovieFileName += "-\(j)"
                   }
                   
                   let movieFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
                   movieFileWrapper.preferredFilename = proposedMovieFileName
                   sceneFileWrapper.addFileWrapper(movieFileWrapper)
                   usedMovieFileNames[proposedMovieFileName.lowercased()] = (j, movieFileWrapper)
                   
                   var movieStringData: String = ""
                   for (k,iRASPAstructure) in movie.frames.enumerated()
                   {
                     let structure = iRASPAstructure.object
                     
                     let exportAtoms: [(elementIdentifier: Int, position: SIMD3<Double>)] = (structure as? AtomViewer)?.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}.compactMap({ (atomModel) -> (elementIdentifier: Int, position: SIMD3<Double>)? in
                       let position = structure.absoluteCartesianModelPosition(for: atomModel.position, replicaPosition: SIMD3<Int32>())
                       return (atomModel.elementIdentifier, position)
                     }) ?? []
                     
                     let stringData: String
                     switch(structure)
                     {
                     case let crystal as Crystal:
                       let unitCell = crystal.cell.unitCell
                       let commentString = "Lattice=\"\(unitCell[0][0]) \(unitCell[0][1]) \(unitCell[0][2]) \(unitCell[1][0]) \(unitCell[1][1]) \(unitCell[1][2]) \(unitCell[2][0]) \(unitCell[2][1]) \(unitCell[2][2])\" "
                       stringData = SKXYZWriter.shared.string(displayName: crystal.displayName, commentString: commentString, atoms: exportAtoms, origin: SIMD3<Double>(0,0,0))
                     case let proteinCrystal as ProteinCrystal:
                       let unitCell = proteinCrystal.cell.unitCell
                       let commentString = "Lattice=\"\(unitCell[0][0]) \(unitCell[0][1]) \(unitCell[0][2]) \(unitCell[1][0]) \(unitCell[1][1]) \(unitCell[1][2]) \(unitCell[2][0]) \(unitCell[2][1]) \(unitCell[2][2])\" "
                       stringData = SKXYZWriter.shared.string(displayName: proteinCrystal.displayName, commentString: commentString, atoms: exportAtoms, origin: SIMD3<Double>(0,0,0))
                     case let molecularCrystal as MolecularCrystal:
                       let unitCell = molecularCrystal.cell.unitCell
                       let commentString = "Lattice=\"\(unitCell[0][0]) \(unitCell[0][1]) \(unitCell[0][2]) \(unitCell[1][0]) \(unitCell[1][1]) \(unitCell[1][2]) \(unitCell[2][0]) \(unitCell[2][1]) \(unitCell[2][2])\" "
                       stringData = SKXYZWriter.shared.string(displayName: molecularCrystal.displayName, commentString: commentString, atoms: exportAtoms, origin: SIMD3<Double>(0,0,0))
                     case let protein as Protein:
                       let boundingBox = protein.cell.boundingBox
                       let unitCell = SKCell(boundingBox: boundingBox).unitCell
                       let commentString = "Lattice=\"\(unitCell[0][0]) \(unitCell[0][1]) \(unitCell[0][2]) \(unitCell[1][0]) \(unitCell[1][1]) \(unitCell[1][2]) \(unitCell[2][0]) \(unitCell[2][1]) \(unitCell[2][2])\" "
                       stringData = SKXYZWriter.shared.string(displayName: protein.displayName, commentString: commentString, atoms: exportAtoms, origin: boundingBox.minimum)
                     case let molecule as Molecule:
                       let boundingBox = molecule.cell.boundingBox
                       let unitCell = SKCell(boundingBox: boundingBox).unitCell
                       let commentString = "Lattice=\"\(unitCell[0][0]) \(unitCell[0][1]) \(unitCell[0][2]) \(unitCell[1][0]) \(unitCell[1][1]) \(unitCell[1][2]) \(unitCell[2][0]) \(unitCell[2][1]) \(unitCell[2][2])\" "
                       stringData = SKXYZWriter.shared.string(displayName: molecule.displayName, commentString: commentString, atoms: exportAtoms, origin: boundingBox.minimum)
                     default:
                       stringData = ""
                       break
                     }
                     
                     
                     
                     movieStringData += stringData
                     
                     if let data = stringData.data(using: .ascii)
                     {
                       let wrapper: FileWrapper = FileWrapper(regularFileWithContents: data)
                       wrapper.preferredFilename = "frame" + "-\(k)" + ".xyz"
                       movieFileWrapper.addFileWrapper(wrapper)
                     }
                   }
                   if let data = movieStringData.data(using: .ascii)
                   {
                     let wrapper: FileWrapper = FileWrapper(regularFileWithContents: data)
                     wrapper.preferredFilename = movie.displayName + "-all" + ".xyz"
                     movieFileWrapper.addFileWrapper(wrapper)
                   }
                 }
               }
               
               try mainFileWrapper.write(to: url, options: FileWrapper.WritingOptions.atomic, originalContentsURL: nil)
             }
             catch
             {
               
             }
           }
         }
       })
     }
   }
   
   @IBAction func exportToVASP(_ sender: NSMenuItem)
   {
     if let project: ProjectStructureNode = self.renderDataSource as? ProjectStructureNode
     {
       let savePanel: NSSavePanel = NSSavePanel()
       savePanel.nameFieldStringValue = "\(project.displayName)-poscars"
       savePanel.canSelectHiddenExtension = true
       
       savePanel.beginSheetModal(for: self.view.window!, completionHandler: { (result) -> Void in
         if result == NSApplication.ModalResponse.OK
         {
           if let url = savePanel.url
           {
             do
             {
               let mainFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
               let scenes: [Scene] = project.sceneList.scenes
               
               var usedSceneFileNames: [String: (sceneId: Int, fileWrapper: FileWrapper)] = [:]
               for (i,scene) in scenes.enumerated()
               {
                 var proposedSceneFileName: String = scene.displayName
                 if let nameCollision = usedSceneFileNames[proposedSceneFileName.lowercased()]
                 {
                   let nameCollisionFileWrapper = nameCollision.fileWrapper
                   mainFileWrapper.removeFileWrapper(nameCollisionFileWrapper)
                   nameCollisionFileWrapper.preferredFilename = proposedSceneFileName + "-\(nameCollision.sceneId)"
                   mainFileWrapper.addFileWrapper(nameCollisionFileWrapper)
                   proposedSceneFileName += "-\(i)"
                 }
                 
                 let sceneFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
                 sceneFileWrapper.preferredFilename = proposedSceneFileName
                 mainFileWrapper.addFileWrapper(sceneFileWrapper)
                 usedSceneFileNames[proposedSceneFileName.lowercased()] = (i, sceneFileWrapper)
                 
                 var usedMovieFileNames: [String: (movieId: Int, fileWrapper: FileWrapper)] = [:]
                 for (j,movie) in scene.movies.enumerated()
                 {
                   var proposedMovieFileName: String = movie.displayName
                   if let nameCollision = usedMovieFileNames[proposedMovieFileName.lowercased()]
                   {
                     let nameCollisionFileWrapper = nameCollision.fileWrapper
                     sceneFileWrapper.removeFileWrapper(nameCollisionFileWrapper)
                     nameCollisionFileWrapper.preferredFilename = proposedMovieFileName + "-\(nameCollision.movieId)"
                     sceneFileWrapper.addFileWrapper(nameCollisionFileWrapper)
                     proposedMovieFileName += "-\(j)"
                   }
                   
                   let movieFileWrapper: FileWrapper = FileWrapper(directoryWithFileWrappers: [:])
                   movieFileWrapper.preferredFilename = proposedMovieFileName
                   sceneFileWrapper.addFileWrapper(movieFileWrapper)
                   usedMovieFileNames[proposedMovieFileName.lowercased()] = (j, movieFileWrapper)
                   
                   var movieStringData: String = ""
                   for (k,iRASPAstructure) in movie.frames.enumerated()
                   {
                     let structure = iRASPAstructure.object
                     
                     let asymmetricAtoms: [SKAsymmetricAtom] = (structure as? AtomViewer)?.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject} ?? []
                     let atomCopies: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
                     
                     let stringData: String
                     switch(structure)
                     {
                     case let crystal as Crystal:
                       let atoms: [(Int, SIMD3<Double>, Bool3)] = atomCopies.compactMap{($0.asymmetricParentAtom.elementIdentifier, fract($0.position), $0.asymmetricParentAtom.isFixed)}
                       stringData = SKVASPWriter.shared.string(displayName: crystal.displayName, cell: crystal.cell , atoms: atoms, atomsAreFractional: true, origin: SIMD3<Double>(0,0,0))
                     case let proteinCrystal as ProteinCrystal:
                       let atoms: [(Int, SIMD3<Double>, Bool3)] = atomCopies.compactMap{($0.asymmetricParentAtom.elementIdentifier, fract(proteinCrystal.cell.convertToFractional($0.position)), $0.asymmetricParentAtom.isFixed)}
                       stringData = SKVASPWriter.shared.string(displayName: proteinCrystal.displayName, cell: proteinCrystal.cell, atoms: atoms, atomsAreFractional: true, origin: SIMD3<Double>(0,0,0))
                     case let crystal as MolecularCrystal:
                       let atoms: [(Int, SIMD3<Double>, Bool3)] = atomCopies.compactMap{($0.asymmetricParentAtom.elementIdentifier, $0.position, $0.asymmetricParentAtom.isFixed)}
                       stringData = SKVASPWriter.shared.string(displayName: crystal.displayName, cell: crystal.cell, atoms: atoms, atomsAreFractional: false, origin: SIMD3<Double>(0,0,0))
                     case let protein as Protein:
                       let boundingBox = protein.cell.boundingBox
                       let atoms: [(Int, SIMD3<Double>, Bool3)] = atomCopies.compactMap{($0.asymmetricParentAtom.elementIdentifier, $0.position, $0.asymmetricParentAtom.isFixed)}
                       stringData = SKVASPWriter.shared.string(displayName: protein.displayName, cell: SKCell(boundingBox: boundingBox), atoms: atoms, atomsAreFractional: false, origin: boundingBox.minimum)
                     case let molecule as Molecule:
                       let boundingBox = molecule.cell.boundingBox
                       let atoms: [(Int, SIMD3<Double>, Bool3)] = atomCopies.compactMap{($0.asymmetricParentAtom.elementIdentifier, $0.position, $0.asymmetricParentAtom.isFixed)}
                       stringData = SKVASPWriter.shared.string(displayName: molecule.displayName, cell: SKCell(boundingBox: boundingBox), atoms: atoms, atomsAreFractional: false, origin: boundingBox.minimum)
                     default:
                       stringData = ""
                       break
                     }
                     
                     movieStringData += stringData
                     
                     if let data = stringData.data(using: .ascii)
                     {
                       let wrapper: FileWrapper = FileWrapper(regularFileWithContents: data)
                       wrapper.preferredFilename = "frame" + "-\(k)" + ".poscar"
                       movieFileWrapper.addFileWrapper(wrapper)
                     }
                   }
                   if let data = movieStringData.data(using: .ascii)
                   {
                     let wrapper: FileWrapper = FileWrapper(regularFileWithContents: data)
                     wrapper.preferredFilename = movie.displayName + "-all" + ".poscar"
                     movieFileWrapper.addFileWrapper(wrapper)
                   }
                 }
               }
               
               try mainFileWrapper.write(to: url, options: FileWrapper.WritingOptions.atomic, originalContentsURL: nil)
             }
             catch
             {
               
             }
           }
         }
       })
     }
   }
  
  
}

