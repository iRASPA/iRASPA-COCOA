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

class AtomGroupStackView: NSStackView
{
  @IBOutlet private weak var textField: NSTextField?
  @IBOutlet private weak var checkBox: NSButton?
  private var groupColorDot: AtomColorDot?
  private var summaryField: NSTextField?
  private var styleBadgeField: NSTextField?

  var isSelected: Bool = false
  {
    didSet
    {
      textField?.cell?.backgroundStyle = isSelected ? NSView.BackgroundStyle.emphasized : NSView.BackgroundStyle.normal
      updateSummaryAppearance()
      updateStyleBadgeAppearance()
    }
  }
  
  override func awakeFromNib()
  {
    super.awakeFromNib()
    configureHorizontalLayout()
  }
  
  /// Keep the name left-aligned whether the row is editable or read-only.
  /// When the text field is not editable it shrinks to its string width; with
  /// `distribution = .fill` that lets the visibility control absorb free space
  /// and pushes the label to the right (noticeable on Gallery / read-only projects).
  func configureHorizontalLayout()
  {
    distribution = .fill
    orientation = .horizontal
    alignment = .centerY
    
    checkBox?.setContentHuggingPriority(.required, for: .horizontal)
    checkBox?.setContentCompressionResistancePriority(.required, for: .horizontal)
    
    textField?.alignment = .left
    textField?.setContentHuggingPriority(.defaultLow, for: .horizontal)
    textField?.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
  }
  
  func configureColorDot(color: NSColor?,
                         isOverridden: Bool,
                         isEnabled: Bool,
                         target: AnyObject?,
                         action: Selector?,
                         toolTip: String?)
  {
    guard let color: NSColor = color else
    {
      groupColorDot?.isHidden = true
      groupColorDot?.toolTip = nil
      return
    }
    
    let dot: AtomColorDot
    if let existing: AtomColorDot = groupColorDot
    {
      dot = existing
    }
    else
    {
      let created: AtomColorDot = AtomColorDot(frame: NSRect(x: 0.0, y: 0.0, width: 12.0, height: 12.0))
      created.translatesAutoresizingMaskIntoConstraints = false
      created.setContentHuggingPriority(.required, for: .horizontal)
      created.setContentCompressionResistancePriority(.required, for: .horizontal)
      if let checkBox: NSButton = self.checkBox,
         let checkIndex: Int = self.arrangedSubviews.firstIndex(of: checkBox)
      {
        self.insertArrangedSubview(created, at: checkIndex + 1)
      }
      else
      {
        self.insertArrangedSubview(created, at: 0)
      }
      self.groupColorDot = created
      dot = created
    }
    
    dot.color = color
    dot.isOverridden = isOverridden
    dot.isEnabled = isEnabled
    dot.target = target
    dot.action = action
    dot.toolTip = toolTip
    dot.isHidden = false
  }
  
  func configureSummary(text: String?, toolTip: String?)
  {
    self.toolTip = toolTip
    guard let text: String = text, !text.isEmpty else
    {
      summaryField?.isHidden = true
      return
    }
    
    let label: NSTextField
    if let existing: NSTextField = summaryField
    {
      label = existing
    }
    else
    {
      let field: NSTextField = NSTextField(labelWithString: "")
      field.font = NSFont.monospacedDigitSystemFont(ofSize: 10.0, weight: .regular)
      field.alignment = .right
      field.lineBreakMode = .byTruncatingTail
      field.isEditable = false
      field.isSelectable = false
      field.isBordered = false
      field.drawsBackground = false
      field.setContentHuggingPriority(.required, for: .horizontal)
      field.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
      if let badge: NSTextField = styleBadgeField,
         let badgeIndex: Int = self.arrangedSubviews.firstIndex(of: badge)
      {
        self.insertArrangedSubview(field, at: badgeIndex)
      }
      else
      {
        self.addArrangedSubview(field)
      }
      self.summaryField = field
      label = field
    }
    
    label.stringValue = text
    label.isHidden = false
    updateSummaryAppearance()
  }
  
  private func updateSummaryAppearance()
  {
    guard let label: NSTextField = summaryField, !label.isHidden else { return }
    label.textColor = isSelected ? NSColor.white.withAlphaComponent(0.85) : NSColor.secondaryLabelColor
  }
  
  func configureStyleBadge(text: String?, toolTip: String?)
  {
    guard let text: String = text, !text.isEmpty else
    {
      styleBadgeField?.isHidden = true
      styleBadgeField?.toolTip = nil
      return
    }
    
    let badge: NSTextField
    if let existing: NSTextField = styleBadgeField
    {
      badge = existing
    }
    else
    {
      let field: NSTextField = NSTextField(labelWithString: "")
      field.font = NSFont.systemFont(ofSize: 10.0, weight: .medium)
      field.alignment = .center
      field.lineBreakMode = .byTruncatingTail
      field.isEditable = false
      field.isSelectable = false
      field.isBordered = false
      field.drawsBackground = false
      field.wantsLayer = true
      field.layer?.cornerRadius = 4.0
      field.layer?.masksToBounds = true
      field.setContentHuggingPriority(.required, for: .horizontal)
      field.setContentCompressionResistancePriority(.required, for: .horizontal)
      self.addArrangedSubview(field)
      self.styleBadgeField = field
      badge = field
    }
    
    badge.stringValue = " \(text) "
    badge.toolTip = toolTip
    badge.isHidden = false
    updateStyleBadgeAppearance()
  }
  
  private func updateStyleBadgeAppearance()
  {
    guard let badge: NSTextField = styleBadgeField, !badge.isHidden else { return }
    if isSelected
    {
      badge.textColor = NSColor.white
      badge.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.22).cgColor
    }
    else
    {
      badge.textColor = NSColor.controlAccentColor
      badge.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
    }
  }
  
  var draggingImageComponents: [NSDraggingImageComponent]
  {
    let component: NSDraggingImageComponent = NSDraggingImageComponent(key: NSDraggingItem.ImageComponentKey.label)
    if let textField = textField
    {
      component.contents = cacheImageOfView(textField)
      component.frame = self.convert(textField.bounds, to: textField)
      return [component]
    }
    else
    {
      return []
    }
  }

  
  func cacheImageOfView(_ view: NSView) -> NSImage
  {
    let bounds: NSRect = view.bounds
    let bitmapImageRep: NSBitmapImageRep = view.bitmapImageRepForCachingDisplay(in: bounds)!
 
    bzero(bitmapImageRep.bitmapData, bitmapImageRep.bytesPerRow * bitmapImageRep.pixelsHigh)
  
    view.cacheDisplay(in: bounds, to: bitmapImageRep)
 
    let imageCache: NSImage = NSImage(size: bitmapImageRep.size)

    imageCache.addRepresentation(bitmapImageRep)
  
    return imageCache
  }
}
