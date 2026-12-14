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
import Foundation

#if os(macOS)

public class LineNumberRulerView: NSRulerView
{
  /// Optional per-line prompt label (e.g. ">>>" or "...") drawn beside the line number.
  /// Returns `(label, isActive)` so the active input prompt can be accented.
  public var promptProvider: ((_ lineNumber: Int) -> (label: String, isActive: Bool)?)? = nil
  {
    didSet
    {
      self.needsDisplay = true
    }
  }

  var font: NSFont!
  {
    didSet
    {
      self.needsDisplay = true
    }
  }
  
  public init(textView: NSTextView)
  {
    super.init(scrollView: textView.enclosingScrollView!, orientation: NSRulerView.Orientation.verticalRuler)
    self.font = textView.font ?? NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
    self.clientView = textView
    
    self.ruleThickness = 30
  }
  
  public required init(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
  
  
  override public func drawHashMarksAndLabels(in rect: NSRect)
  {
    if let textView = self.clientView as? NSTextView
    {
      if let layoutManager = textView.layoutManager
      {
        let relativePoint = self.convert(NSZeroPoint, from: textView)
        let font: NSFont = textView.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let lineNumberAttributes: [NSAttributedString.Key: Any] = [
          .font: font,
          .foregroundColor: NSColor.gray
        ]
        let pastPromptAttributes: [NSAttributedString.Key: Any] = [
          .font: font,
          .foregroundColor: NSColor.secondaryLabelColor
        ]
        let activePromptAttributes: [NSAttributedString.Key: Any] = [
          .font: font,
          .foregroundColor: NSColor.controlAccentColor
        ]

        let hasPromptMode: Bool = (promptProvider != nil)
        let rightEdgeX: CGFloat = self.ruleThickness - 5.0
        
        let drawLineLabel = { (lineNumberString: String, prompt: (label: String, isActive: Bool)?, y: CGFloat) -> Void in
          if hasPromptMode
          {
            if let prompt = prompt, !prompt.label.isEmpty
            {
              let attrs: [NSAttributedString.Key: Any] = prompt.isActive ? activePromptAttributes : pastPromptAttributes
              let promptAtt: NSAttributedString = NSAttributedString(string: prompt.label, attributes: attrs)
              let x: CGFloat = rightEdgeX - promptAtt.size().width
              promptAtt.draw(at: NSPoint(x: x, y: relativePoint.y + y))
            }
          }
          else
          {
            let attString: NSAttributedString = NSAttributedString(string: lineNumberString, attributes: lineNumberAttributes)
            let x: CGFloat = 25 - attString.size().width
            attString.draw(at: NSPoint(x: x, y: relativePoint.y + y))
          }
        }
        
        var visibleRect: NSRect = textView.visibleRect
        visibleRect.origin.x -= textView.textContainerOrigin.x
        visibleRect.origin.y -= textView.textContainerOrigin.y
        
        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textView.textContainer!)
        
        let firstVisibleGlyphCharacterIndex = layoutManager.characterIndexForGlyph(at: visibleGlyphRange.location)
        
        let newLineRegex = try! NSRegularExpression(pattern: "\n", options: [])
        // The line number for the first visible line
        var lineNumber = newLineRegex.numberOfMatches(in: textView.string, options: [], range: NSMakeRange(0, firstVisibleGlyphCharacterIndex)) + 1
        
        var glyphIndexForStringLine = visibleGlyphRange.location
        
        // Go through each line in the string.
        while glyphIndexForStringLine < NSMaxRange(visibleGlyphRange)
        {
          
          // Range of current line in the string.
          let characterRangeForStringLine = (textView.string as NSString).lineRange(for: NSMakeRange( layoutManager.characterIndexForGlyph(at: glyphIndexForStringLine), 0 ))
          let glyphRangeForStringLine = layoutManager.glyphRange(forCharacterRange: characterRangeForStringLine, actualCharacterRange: nil)
          
          
          var glyphIndexForGlyphLine = glyphIndexForStringLine
          var glyphLineCount = 0
          
          while ( glyphIndexForGlyphLine < NSMaxRange(glyphRangeForStringLine) )
          {
            // See if the current line in the string spread across
            // several lines of glyphs
            var effectiveRange = NSMakeRange(0, 0)
            
            // Range of current "line of glyphs". If a line is wrapped,
            // then it will have more than one "line of glyphs"
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndexForGlyphLine, effectiveRange: &effectiveRange, withoutAdditionalLayout: true)
            
            if glyphLineCount > 0
            {
              drawLineLabel("-", nil, lineRect.minY)
            }
            else
            {
              drawLineLabel("\(lineNumber)", promptProvider?(lineNumber), lineRect.minY)
            }
            
            // Move to next glyph line
            glyphLineCount += 1
            glyphIndexForGlyphLine = NSMaxRange(effectiveRange)
          }
          
          glyphIndexForStringLine = NSMaxRange(glyphRangeForStringLine)
          lineNumber += 1
        }
        
        // Draw line number for the extra line at the end of the text
        if layoutManager.extraLineFragmentTextContainer != nil
        {
          drawLineLabel("\(lineNumber)", promptProvider?(lineNumber), layoutManager.extraLineFragmentRect.minY)
        }
      }
    }
  }
}


#endif
