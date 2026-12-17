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

class FrameListTableView: NSTableView
{
  static func sourceListBackgroundColor() -> NSColor
  {
    NSColor(named: "_sourceListBackgroundColor") ?? NSColor.textBackgroundColor
  }
  
  override func menu(for event: NSEvent) -> NSMenu?
  {
    let row = row(at: convert(event.locationInWindow, from: nil))
    return (delegate as? FrameListViewController)?.contextMenu(at: row) ?? super.menu(for: event)
  }

  override var isOpaque: Bool
  {
    return true
  }
  
  override func awakeFromNib()
  {
    super.awakeFromNib()
    applySourceListChrome()
  }
  
  func applySourceListChrome()
  {
    if #available(macOS 11.0, *)
    {
      style = .plain
    }
    
    backgroundColor = Self.sourceListBackgroundColor()
    
    guard let scrollView = enclosingScrollView else { return }
    
    scrollView.drawsBackground = true
    scrollView.backgroundColor = backgroundColor
    scrollView.contentView.drawsBackground = true
    scrollView.contentView.backgroundColor = backgroundColor
  }
  
  override func drawBackground(inClipRect clipRect: NSRect)
  {
    backgroundColor.setFill()
    clipRect.fill()
  }
  
  override var acceptsFirstResponder: Bool
  {
    return true
  }
  
  override func viewDidMoveToWindow()
  {
    super.viewDidMoveToWindow()
    sourceList_installWindowKeyObservation()
    if window != nil
    {
      sourceList_refreshSelectionEmphasis()
    }
  }
  
  override func becomeFirstResponder() -> Bool
  {
    self.enumerateAvailableRowViews({ (rowView, row) in
      rowView.isEmphasized = true
      rowView.needsDisplay = true
    })
    return true
  }
  
  override func resignFirstResponder() -> Bool
  {
    self.enumerateAvailableRowViews({ (rowView, row) in
      rowView.isEmphasized = false
      rowView.needsDisplay = true
    })
    return true
  }
  
  public override func resize(withOldSuperviewSize oldSize: NSSize)
  {
    super.resizeSubviews(withOldSize: oldSize)
    self.enumerateAvailableRowViews { (rowView, index) in
      rowView.needsDisplay = true
    }
  }
  
  public func reloadSelection()
  {
    (self.delegate as? Reloadable)?.reloadData()
  }
}
