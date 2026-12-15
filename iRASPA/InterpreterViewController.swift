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
import UniformTypeIdentifiers

import RenderKit
import iRASPAKit
import LogViewKit
import PythonKit

extension String
{
  /// Calls the given closure with a pointer to the contents of the string,
  /// represented as a null-terminated wchar_t array.
  func withWideChars<Result>(_ body: (UnsafeMutablePointer<wchar_t>) -> Result) -> Result
  {
    var u32: [wchar_t] = self.unicodeScalars.map { wchar_t(bitPattern: $0.value) } + [0]
    return u32.withUnsafeMutableBufferPointer { body($0.baseAddress!) }
  }
}

class InterpreterViewController: NSViewController, WindowControllerConsumer, NSTextViewDelegate
{
  private static var isPythonRuntimeInitialized: Bool = false

  @IBOutlet public weak var segmentedControl: NSSegmentedControl?
  
  // NSTextview must be strong in 'El Capitan'
  @IBOutlet private var pythonScriptView: PythonScriptTextView?
  @IBOutlet private weak var pythonScrollView: NSScrollView?
  
  weak var windowController: iRASPAWindowController?
  {
    didSet
    {
      bridgeContext?.windowController = windowController
    }
  }
  
  var tstate: UnsafeMutablePointer<PyThreadState>? = nil
  var mainModule: PythonObject? = nil
  private var bridgeContext: PythonBridgeContext? = nil
  private var commandHistory: [String] = []
  private var historyCursor: Int = 0
  private var pendingDraftCommand: String = ""
  private var isAwaitingContinuation: Bool = false

  private var currentPrompt: String
  {
    return isAwaitingContinuation ? "..." : ">>>"
  }
  
  // ViewDidLoad: bounds are not yet set (do not do geometry-related setup here)
  override func viewDidLoad()
  {
    super.viewDidLoad()
    
    // add viewMaxXMargin: necessary to avoid LAYOUT_CONSTRAINTS_NOT_SATISFIABLE during swiping
    self.view.autoresizingMask = [.height, .width, .maxXMargin]
        
    setupPython()
    
    pythonScriptView?.setUpLineNumberView()
    pythonScriptView?.activePrompt = currentPrompt
    pythonScriptView?.onDropPythonFiles = { [weak self] urls in
      self?.runDroppedPythonScripts(urls)
    }
    pythonScriptView?.onRequestRunScript = { [weak self] in
      self?.openAndRunPythonScript(self)
    }
    pythonScriptView?.onRequestClearConsole = { [weak self] in
      self?.clearConsole(self)
    }
    
    let banner: String = NSLocalizedString("iRASPA Python Console Ready — type iraspa.help() or drop a .py script here\n", comment: "")
    self.pythonScriptView?.pythonOut(string: NSString(string: banner))
  }
  
  deinit
  {
    mainModule = nil
    pythonScriptView = nil
    if let state: UnsafeMutablePointer<PyThreadState> = tstate
    {
      PythonBridgeRegistry.shared.unregister(threadState: state)
      PyThreadState_Swap(state)
      Py_EndInterpreter(state)
      PyThreadState_Swap(nil)
      tstate = nil
    }
    bridgeContext = nil
  }
  
  func setupPython()
  {
    guard let bundle: Bundle = Bundle(identifier: "nl.darkwing.iRASPA.PythonKit"),
          let pythonHomeString: String = bundle.path(forResource: "python3.9", ofType: nil) else
    {
      return
    }

    if !InterpreterViewController.isPythonRuntimeInitialized
    {
      let pythonProgramString: String = "iRASPA python interpreter"
      let pythonPathString: String = pythonHomeString + ":" + pythonHomeString + "/site-packages"
      
      pythonPathString.withWideChars { wname in
        Py_SetPath(wname)
      }
      pythonProgramString.withWideChars { wname in
        Py_SetProgramName(wname)
      }
      
      // Must be called once before Py_InitializeEx
      initPythonModuleiRASPA()
      Py_InitializeEx(0)
      InterpreterViewController.isPythonRuntimeInitialized = true
    }

    guard let newState: UnsafeMutablePointer<PyThreadState> = Py_NewInterpreter() else
    {
      return
    }
    tstate = newState
    PyThreadState_Swap(newState)

    let context: PythonBridgeContext = PythonBridgeContext(windowController: windowController)
    bridgeContext = context
    PythonBridgeRegistry.shared.register(context: context, for: newState)

    mainModule = Python.import("catch_out")

    PyRun_SimpleString("""
import __main__
import catch_out
import iraspa
import vmd
__main__.iraspa = iraspa
__main__.vmd = vmd
__main__.select = iraspa.select
__main__.atomselect = iraspa.atomselect
__main__.groups = iraspa.groups
__main__.group = iraspa.group
__main__.cbus = iraspa.cbus
__main__.tiles = iraspa.tiles
__main__.polyhedra = iraspa.polyhedra
__main__.assign_building_blocks = iraspa.assign_building_blocks
__main__.camera = iraspa.camera
__main__.movie = iraspa.movie
catch_out.init_console(__main__.__dict__)
""")
    // Discard any startup stdout so the banner stays clean
    _ = mainModule?.catchOut.print()
  }
  
  func runPythonCmd()
  {
    guard let pythonScriptView: PythonScriptTextView = pythonScriptView,
          let state: UnsafeMutablePointer<PyThreadState> = tstate else
    {
      return
    }

    let cmd: String = pythonScriptView.lastCommandLine
    if !cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      if commandHistory.last != cmd
      {
        commandHistory.append(cmd)
      }
      historyCursor = commandHistory.count
      pendingDraftCommand = ""
    }

    pythonScriptView.commitCurrentInputPrompts()
    pythonScriptView.pythonOut(string: "\n")

    let trimmed: String = cmd.trimmingCharacters(in: .whitespacesAndNewlines)
    let shouldTrackUndo: Bool = !isAwaitingContinuation && !trimmed.isEmpty && !trimmed.hasPrefix("#")
    if shouldTrackUndo
    {
      bridgeContext?.beginUndoScope()
    }

    PyThreadState_Swap(state)
    let needsMoreObj: PythonObject? = mainModule?.push_line(cmd)
    let needsMore: Bool = needsMoreObj.flatMap { Bool($0) } ?? false
    isAwaitingContinuation = needsMore

    if !needsMore
    {
      bridgeContext?.flush(pumpDisplay: false)
      bridgeContext?.endUndoScope(actionName: NSLocalizedString("Python Command", comment: ""))
    }

    if let pythonOutputObj: PythonObject = mainModule?.catchOut.print(),
       let outputString: String = String(pythonOutputObj),
       !outputString.isEmpty
    {
      let formatted: String = outputString.hasSuffix("\n") ? outputString : (outputString + "\n")
      pythonScriptView.pythonOut(string: NSString(string: formatted))
    }

    pythonScriptView.activePrompt = currentPrompt
    pythonScriptView.needsDisplay = true
  }

  @IBAction func openAndRunPythonScript(_ sender: Any?)
  {
    let panel: NSOpenPanel = NSOpenPanel()
    panel.title = NSLocalizedString("Run Python Script", comment: "")
    panel.prompt = NSLocalizedString("Run", comment: "")
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = true
    if let pyType: UTType = UTType(filenameExtension: "py")
    {
      panel.allowedContentTypes = [pyType]
    }
    let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
      guard response == .OK, !panel.urls.isEmpty else { return }
      self?.runDroppedPythonScripts(panel.urls)
    }
    if let window: NSWindow = self.view.window
    {
      panel.beginSheetModal(for: window, completionHandler: finish)
    }
    else
    {
      finish(panel.runModal())
    }
  }

  @IBAction func clearConsole(_ sender: Any?)
  {
    if isAwaitingContinuation, let state: UnsafeMutablePointer<PyThreadState> = tstate
    {
      PyThreadState_Swap(state)
      _ = mainModule?.reset_console_buffer()
      isAwaitingContinuation = false
      bridgeContext?.endUndoScope(actionName: "")
    }
    let banner: String = NSLocalizedString("iRASPA Python Console Ready — type iraspa.help() or drop a .py script here\n", comment: "")
    pythonScriptView?.clearConsole(banner: banner)
    pythonScriptView?.activePrompt = currentPrompt
  }

  func runDroppedPythonScripts(_ urls: [URL])
  {
    for url in urls
    {
      runPythonScript(at: url)
    }
  }

  func runPythonScript(at url: URL)
  {
    guard let pythonScriptView: PythonScriptTextView = pythonScriptView,
          let state: UnsafeMutablePointer<PyThreadState> = tstate else
    {
      return
    }

    let didStartAccess: Bool = url.startAccessingSecurityScopedResource()
    defer
    {
      if didStartAccess
      {
        url.stopAccessingSecurityScopedResource()
      }
    }

    if isAwaitingContinuation
    {
      PyThreadState_Swap(state)
      _ = mainModule?.reset_console_buffer()
      isAwaitingContinuation = false
      bridgeContext?.endUndoScope(actionName: "")
    }

    let fileName: String = url.lastPathComponent
    let headerCommand: String = "# Run script: \(fileName)"
    pythonScriptView.replaceCurrentCommandLine(with: headerCommand)
    pythonScriptView.commitCurrentInputPrompts()
    pythonScriptView.pythonOut(string: "\n")

    bridgeContext?.beginUndoScope()

    PyThreadState_Swap(state)
    _ = mainModule?.run_script_file(url.path)

    bridgeContext?.flush(pumpDisplay: false)
    let actionName: String = String(format: NSLocalizedString("Run %@", comment: ""), fileName)
    bridgeContext?.endUndoScope(actionName: actionName)

    if let pythonOutputObj: PythonObject = mainModule?.catchOut.print(),
       let outputString: String = String(pythonOutputObj),
       !outputString.isEmpty
    {
      let formatted: String = outputString.hasSuffix("\n") ? outputString : (outputString + "\n")
      pythonScriptView.pythonOut(string: NSString(string: formatted))
    }

    pythonScriptView.activePrompt = currentPrompt
    let end: Int = (pythonScriptView.string as NSString).length
    pythonScriptView.setSelectedRange(NSMakeRange(end, 0))
    pythonScriptView.scrollRangeToVisible(NSMakeRange(end, 0))
    pythonScriptView.needsDisplay = true
    self.view.window?.makeFirstResponder(pythonScriptView)
  }

  private func navigateHistory(delta: Int)
  {
    guard let pythonScriptView: PythonScriptTextView = pythonScriptView,
          !commandHistory.isEmpty else
    {
      return
    }

    if historyCursor == commandHistory.count && delta < 0
    {
      pendingDraftCommand = pythonScriptView.lastCommandLine
    }

    let nextIndex: Int = min(max(0, historyCursor + delta), commandHistory.count)
    guard nextIndex != historyCursor else { return }
    historyCursor = nextIndex

    if historyCursor == commandHistory.count
    {
      pythonScriptView.replaceCurrentCommandLine(with: pendingDraftCommand)
    }
    else
    {
      pythonScriptView.replaceCurrentCommandLine(with: commandHistory[historyCursor])
    }
  }
  
  func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool
  {
    guard let pythonScriptView: PythonScriptTextView = self.pythonScriptView,
          self.pythonScriptView === textView else
    {
      return false
    }

    switch commandSelector
    {
    case #selector(insertNewline(_:)):
      self.runPythonCmd()
      let end: Int = (pythonScriptView.string as NSString).length
      pythonScriptView.setSelectedRange(NSMakeRange(end, 0))
      pythonScriptView.scrollRangeToVisible(NSMakeRange(end, 0))
      return true
    case #selector(insertLineBreak(_:)):
      pythonScriptView.textStorage?.mutableString.append("\n")
      pythonScriptView.lineNumberRulerView?.needsDisplay = true
      pythonScriptView.scrollRangeToVisible(NSMakeRange((pythonScriptView.string as NSString).length, 0))
      return true
    case #selector(cancelOperation(_:)):
      if isAwaitingContinuation, let state: UnsafeMutablePointer<PyThreadState> = tstate
      {
        PyThreadState_Swap(state)
        _ = mainModule?.reset_console_buffer()
        isAwaitingContinuation = false
        bridgeContext?.endUndoScope(actionName: "")
        pythonScriptView.commitCurrentInputPrompts()
        pythonScriptView.pythonOut(string: "\n")
        pythonScriptView.activePrompt = currentPrompt
        return true
      }
      return false
    case #selector(moveUp(_:)):
      navigateHistory(delta: -1)
      return true
    case #selector(moveDown(_:)):
      navigateHistory(delta: 1)
      return true
    case #selector(moveToBeginningOfParagraph(_:)),
         #selector(moveToBeginningOfLine(_:)):
      pythonScriptView.setSelectedRange(NSMakeRange(pythonScriptView.previousTextCount, 0))
      return true
    case #selector(moveLeft(_:)),
         #selector(moveBackward(_:)),
         #selector(moveWordLeft(_:)),
         #selector(moveLeftAndModifySelection(_:)),
         #selector(moveBackwardAndModifySelection(_:)),
         #selector(moveWordBackwardAndModifySelection(_:)),
         #selector(moveWordLeftAndModifySelection(_:)),
         #selector(deleteBackward(_:)),
         #selector(deleteBackwardByDecomposingPreviousCharacter(_:)),
         #selector(deleteWordBackward(_:)):
      return pythonScriptView.selectedRanges[0].rangeValue.location <= pythonScriptView.previousTextCount
    case #selector(moveToBeginningOfDocument(_:)),
         #selector(moveUpAndModifySelection(_:)),
         #selector(pageUpAndModifySelection(_:)),
         #selector(moveParagraphBackwardAndModifySelection(_:)),
         #selector(moveToBeginningOfParagraphAndModifySelection(_:)),
         #selector(moveToBeginningOfDocumentAndModifySelection(_:)),
         #selector(scrollToBeginningOfDocument(_:)),
         #selector(deleteToBeginningOfParagraph(_:)),
         #selector(scrollPageUp(_:)),
         #selector(scrollLineUp(_:)),
         #selector(pageUp(_:)):
      return true
    default:
      return false
    }
  }
  
  func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool
  {
    if let pythonScriptView: PythonScriptTextView = self.pythonScriptView
    {
      return affectedCharRange.location >= pythonScriptView.previousTextCount
    }
    return false
  }
}
