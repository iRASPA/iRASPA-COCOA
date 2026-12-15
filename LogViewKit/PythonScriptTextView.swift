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

public class PythonScriptTextView: LineNumberView
{
  public var previousTextCount: Int = 0
  private var committedLinePrompts: [Int: String] = [:]
  private var isHighlightingPythonDrop: Bool = false
  public var onDropPythonFiles: (([URL]) -> Void)? = nil
  public var onRequestRunScript: (() -> Void)? = nil
  public var onRequestClearConsole: (() -> Void)? = nil
  public var activePrompt: String = ">>>"
  {
    didSet
    {
      self.lineNumberRulerView?.needsDisplay = true
    }
  }
  
  public required init?(coder: NSCoder)
  {
    super.init(coder: coder)
   
    self.isRichText = true
    self.isAutomaticDataDetectionEnabled = false
    self.isAutomaticLinkDetectionEnabled = false
    
    self.isAutomaticQuoteSubstitutionEnabled = false
    self.isAutomaticDashSubstitutionEnabled = false
    self.isAutomaticSpellingCorrectionEnabled = false
    self.isContinuousSpellCheckingEnabled = false
    self.isAutomaticTextReplacementEnabled = false
    self.enabledTextCheckingTypes = 0
    
    self.isEditable = true
    self.isSelectable = true
    
    self.font = NSFont.userFixedPitchFont(ofSize: NSFont.systemFontSize)
    self.registerForDraggedTypes([.fileURL, .string])
  }

  public override func setUpLineNumberView()
  {
    super.setUpLineNumberView()
    if let ruler: LineNumberRulerView = self.lineNumberRulerView
    {
      ruler.ruleThickness = 34
      ruler.promptProvider = { [weak self] lineNumber in
        return self?.gutterPrompt(forLine: lineNumber)
      }
    }
  }

  private func lineNumber(atUTF16Offset offset: Int) -> Int
  {
    let nsString: NSString = self.string as NSString
    let clamped: Int = min(max(0, offset), nsString.length)
    var line: Int = 1
    for i in 0..<clamped
    {
      if nsString.character(at: i) == 10 // '\n'
      {
        line += 1
      }
    }
    return line
  }

  private func gutterPrompt(forLine lineNumber: Int) -> (label: String, isActive: Bool)?
  {
    let inputStartLine: Int = self.lineNumber(atUTF16Offset: previousTextCount)
    if lineNumber < inputStartLine
    {
      if let committed: String = committedLinePrompts[lineNumber]
      {
        return (label: committed, isActive: false)
      }
      return nil
    }
    if lineNumber == inputStartLine
    {
      return (label: activePrompt, isActive: true)
    }
    return (label: "...", isActive: true)
  }

  /// Freezes the gutter prompt labels (`>>>` / `...`) for the command lines about to be executed.
  public func commitCurrentInputPrompts()
  {
    let startLine: Int = self.lineNumber(atUTF16Offset: previousTextCount)
    let endLine: Int = self.lineNumber(atUTF16Offset: (self.string as NSString).length)
    committedLinePrompts[startLine] = activePrompt
    if endLine > startLine
    {
      for ln in (startLine + 1)...endLine
      {
        committedLinePrompts[ln] = "..."
      }
    }
    self.lineNumberRulerView?.needsDisplay = true
  }
  
  deinit
  {
    //Swift.print("deinit: PythonScriptTextView")
  }
  
  public var lastCommandLine: String
  {
    let nsString: NSString = self.string as NSString
    let clampedOffset: Int = min(max(0, previousTextCount), nsString.length)
    return nsString.substring(from: clampedOffset)
  }

  public func replaceCurrentCommandLine(with command: String)
  {
    guard let storage: NSTextStorage = self.layoutManager?.textStorage else { return }
    let totalLength: Int = (self.string as NSString).length
    let start: Int = min(max(0, previousTextCount), totalLength)
    let range: NSRange = NSMakeRange(start, totalLength - start)
    let replacement: NSAttributedString = NSAttributedString(
      string: command,
      attributes: [
        .foregroundColor: NSColor.textColor,
        .font: self.font ?? NSFont.userFixedPitchFont(ofSize: NSFont.systemFontSize) as Any
      ]
    )
    storage.replaceCharacters(in: range, with: replacement)
    let newEnd: Int = (self.string as NSString).length
    self.setSelectedRange(NSMakeRange(newEnd, 0))
    self.scrollRangeToVisible(NSMakeRange(newEnd, 0))
    self.lineNumberRulerView?.needsDisplay = true
  }
  
  public func pythonOut(string: NSString)
  {
    let attributedString: NSTextStorage = NSTextStorage(string: string as String, attributes: [.foregroundColor : NSColor.textColor])
    attributedString.font = self.font
    self.layoutManager?.textStorage?.append(attributedString)
    
    let newLength: Int = (self.string as NSString).length
    self.scrollRangeToVisible(NSMakeRange(newLength, 0))
      
    self.previousTextCount = newLength
    
    self.lineNumberRulerView?.needsDisplay = true
  }
  
  var mouseLocation: NSPoint? = nil
  var previousCursorLocation: Int? = nil
  
  public override func mouseDown(with event: NSEvent)
  {
    self.mouseLocation = self.convert(event.locationInWindow, from: nil)
    self.previousCursorLocation = self.selectedRanges[0].rangeValue.location
    
    super.mouseDown(with: event)
    self.mouseLocation = nil
  }
  
  public override func paste(_ sender: Any?)
  {
    guard let raw: String = NSPasteboard.general.string(forType: .string) else
    {
      super.paste(sender)
      return
    }
    let normalized: String = raw
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .trimmingCharacters(in: CharacterSet(charactersIn: "\n"))

    let lines: [String] = normalized.components(separatedBy: "\n").map { line -> String in
      if line.hasPrefix(">>> ") { return String(line.dropFirst(4)) }
      if line.hasPrefix("... ") { return String(line.dropFirst(4)) }
      return line
    }

    let formatted: String = lines.joined(separator: "\n")

    if self.selectedRanges[0].rangeValue.location < self.previousTextCount
    {
      let end: Int = (self.string as NSString).length
      self.setSelectedRange(NSMakeRange(end, 0))
    }
    self.insertText(formatted, replacementRange: self.selectedRange())
    self.lineNumberRulerView?.needsDisplay = true
  }

  public override func keyDown(with event: NSEvent)
  {
    if self.selectedRanges[0].rangeValue.location < self.previousTextCount,
      let previousCursorLocation = self.previousCursorLocation
    {
      setSelectedRange(NSMakeRange(max(previousCursorLocation, self.previousTextCount), 0))
    }
    
    super.keyDown(with: event)
  }
  
  public override func updateInsertionPointStateAndRestartTimer(_ restartFlag: Bool)
  {
    if let _ = mouseLocation
    {
      if self.selectedRanges[0].rangeValue.location < self.previousTextCount
      {
        return
      }
    }
    
    super.updateInsertionPointStateAndRestartTimer(restartFlag)
    
    self.lineNumberRulerView?.needsDisplay = true
  }
  
  private let caretSize: CGFloat = 8
  
  public override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool)
  {
    var rect = rect
    rect.size.width = caretSize
    super.drawInsertionPoint(in: rect, color: NSColor.systemGray, turnedOn: flag)
  }
  
  public override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool)
  {
    var rect = rect
    rect.size.width += caretSize - 1
    super.setNeedsDisplay(rect, avoidAdditionalLayout: flag)
  }

  // MARK: - Clear Console & Context Menu

  public func clearConsole(banner: String)
  {
    self.committedLinePrompts.removeAll()
    self.string = ""
    self.previousTextCount = 0
    if !banner.isEmpty
    {
      self.pythonOut(string: NSString(string: banner))
    }
    let end: Int = (self.string as NSString).length
    self.setSelectedRange(NSMakeRange(end, 0))
    self.scrollRangeToVisible(NSMakeRange(end, 0))
    self.lineNumberRulerView?.needsDisplay = true
  }

  public override func menu(for event: NSEvent) -> NSMenu?
  {
    let menu: NSMenu = super.menu(for: event) ?? NSMenu()
    var insertionIndex: Int = 0
    if onRequestRunScript != nil
    {
      let runItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Run Python Script…", comment: ""),
                                           action: #selector(handleRunScriptMenuItem(_:)),
                                           keyEquivalent: "")
      runItem.target = self
      menu.insertItem(runItem, at: insertionIndex)
      insertionIndex += 1
    }
    if onRequestClearConsole != nil
    {
      let clearItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Clear Console", comment: ""),
                                             action: #selector(handleClearConsoleMenuItem(_:)),
                                             keyEquivalent: "")
      clearItem.target = self
      menu.insertItem(clearItem, at: insertionIndex)
      insertionIndex += 1
    }
    if insertionIndex > 0
    {
      menu.insertItem(NSMenuItem.separator(), at: insertionIndex)
    }
    return menu
  }

  @objc private func handleRunScriptMenuItem(_ sender: Any?)
  {
    onRequestRunScript?()
  }

  @objc private func handleClearConsoleMenuItem(_ sender: Any?)
  {
    onRequestClearConsole?()
  }

  // MARK: - Drag & Drop .py Scripts

  private func pythonScriptURLs(from sender: NSDraggingInfo) -> [URL]
  {
    let pasteboard: NSPasteboard = sender.draggingPasteboard
    guard let urls: [URL] = pasteboard.readObjects(forClasses: [NSURL.self],
                                                   options: [.urlReadingFileURLsOnly: true]) as? [URL] else
    {
      return []
    }
    return urls.filter { $0.pathExtension.lowercased() == "py" }
  }

  private func setPythonDropHighlight(_ active: Bool)
  {
    guard isHighlightingPythonDrop != active else { return }
    isHighlightingPythonDrop = active
    let targetView: NSView = self.enclosingScrollView ?? self
    targetView.wantsLayer = true
    if active
    {
      targetView.layer?.borderWidth = 2.0
      targetView.layer?.borderColor = NSColor.controlAccentColor.cgColor
      targetView.layer?.cornerRadius = 4.0
    }
    else
    {
      targetView.layer?.borderWidth = 0.0
      targetView.layer?.borderColor = nil
    }
  }

  public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation
  {
    if !pythonScriptURLs(from: sender).isEmpty
    {
      setPythonDropHighlight(true)
      return .copy
    }
    return super.draggingEntered(sender)
  }

  public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation
  {
    if !pythonScriptURLs(from: sender).isEmpty
    {
      setPythonDropHighlight(true)
      return .copy
    }
    return super.draggingUpdated(sender)
  }

  public override func draggingExited(_ sender: NSDraggingInfo?)
  {
    setPythonDropHighlight(false)
    super.draggingExited(sender)
  }

  public override func draggingEnded(_ sender: NSDraggingInfo)
  {
    setPythonDropHighlight(false)
    super.draggingEnded(sender)
  }

  public override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool
  {
    if !pythonScriptURLs(from: sender).isEmpty
    {
      return true
    }
    return super.prepareForDragOperation(sender)
  }

  public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool
  {
    let urls: [URL] = pythonScriptURLs(from: sender)
    setPythonDropHighlight(false)
    if !urls.isEmpty
    {
      onDropPythonFiles?(urls)
      return true
    }
    return super.performDragOperation(sender)
  }
 
}
#endif
