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
import RenderKit
import iRASPAKit

// each detail-viewer must define these
protocol Collapsable: AnyObject
{
  var rightSplitViewItem: NSSplitViewItem? {get}
  var bottomSplitViewItem: NSSplitViewItem? {get}
}


class DetailTabViewController: NSTabViewController, WindowControllerConsumer, Reloadable
{
  private var selectedTabViewController: NSViewController?
  {
    let index: Int = self.selectedTabViewItemIndex
    guard self.tabViewItems.indices.contains(index) else { return nil }
    return self.tabViewItems[index].viewController
  }

  var rightSplitViewItem: NSSplitViewItem?
  {
    return (self.selectedTabViewController as? Collapsable)?.rightSplitViewItem
  }
  
  var bottomSplitViewItem: NSSplitViewItem?
  {
    return (self.selectedTabViewController as? Collapsable)?.bottomSplitViewItem
  }
  
  weak var windowController: iRASPAWindowController?
  {
    didSet
    {
      windowController?.detailTabViewController = self
    }
  }
  
  func reloadData()
  {
    debugPrint("DetailTabViewController reload")
    (self.selectedTabViewController as? Reloadable)?.reloadData()
  }
  
  var renderViewController: RenderTabViewController?
  {
    guard self.tabViewItems.indices.contains(0),
          let root = self.tabViewItems[0].viewController,
          root.children.indices.contains(0) else { return nil }
    return root.children[0].children.first as? RenderTabViewController
  }
  
  var directoryViewController: DirectoryViewController?
  {
    guard self.selectedTabViewItemIndex == 1,
          self.tabViewItems.indices.contains(1) else { return nil }
    return self.tabViewItems[1].viewController as? DirectoryViewController
  }
  
  var structureDetailTabViewController: StructureDetailTabViewController?
  {
    // Frame and selection updates still target the inspector while building.
    guard let root = tabViewItems.first?.viewController as? StructureViewController,
          let sidebar = root.splitViewItems.last?.viewController as? StructureSidebarTabViewController else { return nil }
    return sidebar.details?.children.first as? StructureDetailTabViewController
  }
  
  public enum ProjectViewType: Int
  {
    case structureVisualisation = 0
    case directoryBrowser = 1
    case VASP = 2
    case RASPA = 3
    case CP2K = 4
  }
  
  override func viewDidLoad()
  {
    super.viewDidLoad()

    // add viewMaxXMargin: necessary to avoid LAYOUT_CONSTRAINTS_NOT_SATISFIABLE during swiping
    self.view.autoresizingMask = [.height, .width, .maxXMargin]    
  }
  
  override func cancelOperation(_ sender: Any?)
  {
    self.selectedTabViewController?.cancelOperation(sender)
  }

  // shift-option-up
  override func moveParagraphBackwardAndModifySelection(_ sender: Any?)
  {
    self.selectedTabViewController?.moveParagraphBackwardAndModifySelection(sender)
  }
  
  // shift-option-down
  override func moveParagraphForwardAndModifySelection(_ sender: Any?)
  {
    self.selectedTabViewController?.moveParagraphForwardAndModifySelection(sender)
  }
  
  // shift-option-left
  override func moveWordLeftAndModifySelection(_ sender: Any?)
  {
    self.selectedTabViewController?.moveWordLeftAndModifySelection(sender)
  }
  
  // shift-option-right
  override func moveWordRightAndModifySelection(_ sender: Any?)
  {
    self.selectedTabViewController?.moveWordRightAndModifySelection(sender)
  }
}
