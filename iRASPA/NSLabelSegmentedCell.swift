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

class NSLabelSegmentedControl: NSSegmentedControl
{
  var label: NSString = ""
  {
    didSet
    {
      if oldValue != label
      {
        self.needsDisplay = true
      }
    }
  }

  override var wantsUpdateLayer: Bool
  {
    return false
  }

  override init(frame frameRect: NSRect)
  {
    super.init(frame: frameRect)
    configureSegments()
  }

  required init?(coder: NSCoder)
  {
    super.init(coder: coder)
    configureSegments()
  }

  override func awakeFromNib()
  {
    super.awakeFromNib()
    configureSegments()
  }

  private func configureSegments()
  {
    self.segmentDistribution = .fillEqually
    for segment in 0..<self.segmentCount
    {
      self.setWidth(0.0, forSegment: segment)
      self.setLabel("", forSegment: segment)
    }
  }

  override func setSelected(_ selected: Bool, forSegment segment: Int)
  {
    super.setSelected(selected, forSegment: segment)
    self.needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect)
  {
    drawSegmentedPill(in: self.bounds)
  }

  func drawSegmentedPill(in frame: NSRect)
  {
    let count: Int = max(self.segmentCount, 1)
    let capsuleRect: NSRect = frame.insetBy(dx: 1.0, dy: 1.0)
    guard capsuleRect.width > 2.0, capsuleRect.height > 2.0 else { return }

    let cornerRadius: CGFloat = min(capsuleRect.height * 0.5, 5.0)
    let capsulePath: NSBezierPath = NSBezierPath(roundedRect: capsuleRect, xRadius: cornerRadius, yRadius: cornerRadius)

    let effectiveAlpha: CGFloat = self.isEnabled ? 1.0 : 0.5
    let segmentWidth: CGFloat = capsuleRect.width / CGFloat(count)

    NSGraphicsContext.saveGraphicsState()
    capsulePath.addClip()

    // Base unselected pill background (matches native subtle light/dark capsule)
    NSColor.labelColor.withAlphaComponent(0.08 * effectiveAlpha).setFill()
    capsuleRect.fill()

    // Highlight selected segments (fixed x / y / z axes)
    let accentColor: NSColor = NSColor.controlAccentColor.withAlphaComponent(effectiveAlpha)
    for segment in 0..<count where self.isSelected(forSegment: segment)
    {
      let segRect: NSRect = NSRect(
        x: capsuleRect.minX + CGFloat(segment) * segmentWidth,
        y: capsuleRect.minY,
        width: segmentWidth,
        height: capsuleRect.height
      )
      accentColor.setFill()
      segRect.fill()
    }

    // Subtle segment dividers that do not obscure the label
    NSColor.labelColor.withAlphaComponent(0.12 * effectiveAlpha).setFill()
    for divider in 1..<count
    {
      let x: CGFloat = (capsuleRect.minX + CGFloat(divider) * segmentWidth).rounded()
      let dividerRect: NSRect = NSRect(
        x: x,
        y: capsuleRect.minY + 2.0,
        width: 1.0,
        height: max(0.0, capsuleRect.height - 4.0)
      )
      dividerRect.fill()
    }

    // Draw centered label, scaling font size down cleanly when needed to fit
    let text: String = self.label as String
    if !text.isEmpty
    {
      let horizontalPadding: CGFloat = 4.0
      let availableWidth: CGFloat = max(4.0, capsuleRect.width - 2.0 * horizontalPadding)
      let maxFontSize: CGFloat = min(11.0, max(8.0, capsuleRect.height - 3.0))
      let minFontSize: CGFloat = 6.5

      let paragraph: NSMutableParagraphStyle = NSMutableParagraphStyle()
      paragraph.alignment = .center
      paragraph.lineBreakMode = .byTruncatingMiddle

      var fontSize: CGFloat = maxFontSize
      var font: NSFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
      let baseWidth: CGFloat = (text as NSString).size(withAttributes: [.font: font]).width
      if baseWidth > availableWidth, baseWidth > 0.0
      {
        fontSize = max(minFontSize, floor(fontSize * (availableWidth / baseWidth) * 2.0) / 2.0)
        font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
      }

      let measuredSize: NSSize = (text as NSString).size(withAttributes: [.font: font])
      let opticalOffset: CGFloat = (self.isFlipped ? 1.0 : -1.0) * (-font.descender * 0.2)
      let textRect: NSRect = NSRect(
        x: capsuleRect.minX + horizontalPadding,
        y: capsuleRect.midY - measuredSize.height * 0.5 + opticalOffset,
        width: availableWidth,
        height: measuredSize.height
      )

      let unselectedTextColor: NSColor = self.isEnabled ? NSColor.labelColor : NSColor.disabledControlTextColor
      let selectedTextColor: NSColor = NSColor.white.withAlphaComponent(effectiveAlpha)

      for segment in 0..<count
      {
        let segRect: NSRect = NSRect(
          x: capsuleRect.minX + CGFloat(segment) * segmentWidth,
          y: capsuleRect.minY,
          width: segmentWidth,
          height: capsuleRect.height
        )
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: segRect).addClip()
        let textColor: NSColor = self.isSelected(forSegment: segment) ? selectedTextColor : unselectedTextColor
        (text as NSString).draw(in: textRect, withAttributes: [
          .font: font,
          .paragraphStyle: paragraph,
          .foregroundColor: textColor
        ])
        NSGraphicsContext.restoreGraphicsState()
      }
    }

    NSGraphicsContext.restoreGraphicsState()

    // Subtle capsule outline for definition on light, dark, and selected rows
    NSColor.labelColor.withAlphaComponent(0.15 * effectiveAlpha).setStroke()
    capsulePath.lineWidth = 0.5
    capsulePath.stroke()
  }
}

class NSLabelSegmentedCell: NSSegmentedCell
{
  override func draw(withFrame cellFrame: NSRect, in controlView: NSView)
  {
    if let segmentedControl: NSLabelSegmentedControl = controlView as? NSLabelSegmentedControl
    {
      segmentedControl.drawSegmentedPill(in: cellFrame)
      return
    }
    super.draw(withFrame: cellFrame, in: controlView)
  }

  // Draws the image and label of the segment in the specified view.
  override func drawSegment(_ segment: Int, inFrame frame: NSRect, with controlView: NSView)
  {
    
  }
}
