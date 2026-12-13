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
import iRASPAKit

/// protocol to setting the index generically for all projects
protocol SelectionIndex: AnyObject
{
  func setSelectionIndex(index: Int)
}

/// protocol to use the projectController generically for all viewers
protocol ProjectController
{
  func initializeData()
  func importFileOpenPanel()
  func reloadData()
  func switchToCurrentProject()
  var projectsView: NSView? {get}
}

/// MasterTabViewController controls the "Structure viewer" and the "Directory Viewer"
///
/// Note: VASP Viewer is to be added as future work
public class MasterTabViewController: NSTabViewController, WindowControllerConsumer, Reloadable, ProjectController
{
  weak var windowController: iRASPAWindowController?
  {
    didSet
    {
      windowController?.masterTabViewController = self
    }
  }
  
  private var selectedTabViewController: NSViewController?
  {
    let index: Int = self.selectedTabViewItemIndex
    guard self.tabViewItems.indices.contains(index) else { return nil }
    return self.tabViewItems[index].viewController
  }

  /// Gets the current masterViewController as a ProjectController
  ///
  /// Note: tab-index 0 is the "Structure viewer", tab index 1 is the "Directory viewer"
  ///
  /// - returns: the current viewController of the selected tab as a ProjectController.
  var masterViewController: (ProjectController & SelectionIndex)?
  {
    return self.selectedTabViewController as? (ProjectController & SelectionIndex)
  }
  
  func initializeData()
  {
    (self.selectedTabViewController as? ProjectController)?.initializeData()
  }
  
  func importFileOpenPanel()
  {
    (self.selectedTabViewController as? ProjectController)?.importFileOpenPanel()
  }
  
  var projectsView: NSView?
  {
    return (self.selectedTabViewController as? ProjectController)?.projectsView
  }
  
  func switchToCurrentProject()
  {
    (self.selectedTabViewController as? ProjectController)?.switchToCurrentProject()
  }
  
  func reloadData()
  {
    (self.selectedTabViewController as? Reloadable)?.reloadData()
  }

  func reloadAllProjectLists(excluding source: ProjectViewController? = nil)
  {
    for item in self.tabViewItems
    {
      if let vc = item.viewController
      {
        for child in vc.children
        {
          if let pvc = child as? ProjectViewController, pvc !== source
          {
            pvc.reloadData()
          }
          else
          {
            for grandchild in child.children
            {
              if let pvc = grandchild as? ProjectViewController, pvc !== source
              {
                pvc.reloadData()
              }
            }
          }
        }
      }
    }
  }
}
