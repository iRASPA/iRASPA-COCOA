/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Sofia Calero, Thijs J.H. Vlugt.

 D.Dubbeldam@uva.nl            http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 scaldia@upo.es                http://www.upo.es/raspa/sofiacalero.php
 t.j.h.vlugt@tudelft.nl        http://homepage.tudelft.nl/v9k6y

 Permission is hereby granted, free of charge, to any person obtaining a copy
 of this software and associated documentation files (the "Software"), to deal
 in the Software without restriction, including without limitation the rights
 to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in
 all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 THE SOFTWARE.
 *************************************************************************************************************/

import Cocoa

enum MoviePlaybackMode: Int
{
  case loop = 0
  case pingPong = 1
  case once = 2

  var next: MoviePlaybackMode
  {
    switch self
    {
    case .loop: return .pingPong
    case .pingPong: return .once
    case .once: return .loop
    }
  }

  var symbolName: String
  {
    switch self
    {
    case .loop: return "repeat"
    case .pingPong: return "arrow.left.arrow.right"
    case .once: return "arrow.right.to.line"
    }
  }

  var toolTipText: String
  {
    switch self
    {
    case .loop: return NSLocalizedString("Playback Mode: Loop (Click to switch to Ping-Pong)", comment: "")
    case .pingPong: return NSLocalizedString("Playback Mode: Ping-Pong (Click to switch to Play Once)", comment: "")
    case .once: return NSLocalizedString("Playback Mode: Play Once (Click to switch to Loop)", comment: "")
    }
  }
}

enum MoviePlaybackDirection: Int
{
  case backward = -1
  case paused = 0
  case forward = 1
}

protocol MoviePlayerPanelDelegate: AnyObject
{
  func moviePlayerGoToFirstFrame(_ panel: MoviePlayerPanel)
  func moviePlayerStepBackward(_ panel: MoviePlayerPanel)
  func moviePlayerTogglePlayBackward(_ panel: MoviePlayerPanel)
  func moviePlayerTogglePlayForward(_ panel: MoviePlayerPanel)
  func moviePlayerStepForward(_ panel: MoviePlayerPanel)
  func moviePlayerGoToLastFrame(_ panel: MoviePlayerPanel)
  func moviePlayer(_ panel: MoviePlayerPanel, scrubToFrame index: Int, isFinished: Bool)
  func moviePlayer(_ panel: MoviePlayerPanel, jumpToFrame index: Int)
  func moviePlayerCyclePlaybackMode(_ panel: MoviePlayerPanel)
  func moviePlayer(_ panel: MoviePlayerPanel, didSelectFPS fps: Int)
}

/// Two-row rounded movie playback transport and scrubber card hosted inside Camera ▸ Pictures/Movies.
final class MoviePlayerPanel: NSView, NSTextFieldDelegate
{
  static let inspectorHeight: CGFloat = 78.0
  private static let presetFPSValues: [Int] = [5, 10, 15, 24, 30, 60]

  weak var delegate: MoviePlayerPanelDelegate?

  private let cardContainer: NSView = NSView()
  private let firstButton: NSButton = NSButton()
  private let prevButton: NSButton = NSButton()
  private let playBackwardButton: NSButton = NSButton()
  private let playForwardButton: NSButton = NSButton()
  private let nextButton: NSButton = NSButton()
  private let lastButton: NSButton = NSButton()
  private let modeButton: NSButton = NSButton()
  private let fpsPopUp: NSPopUpButton = NSPopUpButton(frame: .zero, pullsDown: false)
  private let scrubberSlider: NSSlider = NSSlider(value: 0.0, minValue: 0.0, maxValue: 1.0, target: nil, action: nil)
  private let frameField: NSTextField = NSTextField(string: "1")
  private let frameTotalLabel: NSTextField = NSTextField(labelWithString: "/ 1")

  private var frameCount: Int = 1
  private var currentFrameIndex: Int = 0
  private var isEditingFrameField: Bool = false

  override init(frame frameRect: NSRect)
  {
    super.init(frame: frameRect)
    setupView()
  }

  required init?(coder: NSCoder)
  {
    super.init(coder: coder)
    setupView()
  }

  private func setupView()
  {
    cardContainer.translatesAutoresizingMaskIntoConstraints = false
    cardContainer.wantsLayer = true
    cardContainer.layer?.cornerRadius = 8.0
    cardContainer.layer?.masksToBounds = true
    cardContainer.layer?.borderWidth = 0.75
    updateCardColors()

    configureTransportButton(firstButton, symbol: "backward.end.fill", pointSize: 13.0, toolTip: NSLocalizedString("First Frame", comment: ""), action: #selector(firstClicked(_:)))
    configureTransportButton(prevButton, symbol: "backward.frame.fill", pointSize: 13.0, toolTip: NSLocalizedString("Previous Frame (←)", comment: ""), action: #selector(prevClicked(_:)))
    configureTransportButton(playBackwardButton, symbol: "arrowtriangle.backward.fill", pointSize: 14.0, toolTip: NSLocalizedString("Play Backward", comment: ""), action: #selector(playBackwardClicked(_:)))
    configureTransportButton(playForwardButton, symbol: "play.fill", pointSize: 14.0, toolTip: NSLocalizedString("Play / Pause (Space)", comment: ""), action: #selector(playForwardClicked(_:)))
    configureTransportButton(nextButton, symbol: "forward.frame.fill", pointSize: 13.0, toolTip: NSLocalizedString("Next Frame (→)", comment: ""), action: #selector(nextClicked(_:)))
    configureTransportButton(lastButton, symbol: "forward.end.fill", pointSize: 13.0, toolTip: NSLocalizedString("Last Frame", comment: ""), action: #selector(lastClicked(_:)))
    configureTransportButton(modeButton, symbol: MoviePlaybackMode.loop.symbolName, pointSize: 13.0, toolTip: MoviePlaybackMode.loop.toolTipText, action: #selector(modeClicked(_:)))

    fpsPopUp.translatesAutoresizingMaskIntoConstraints = false
    fpsPopUp.isBordered = false
    fpsPopUp.controlSize = .small
    fpsPopUp.font = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .regular)
    fpsPopUp.target = self
    fpsPopUp.action = #selector(fpsChanged(_:))
    fpsPopUp.toolTip = NSLocalizedString("Playback Frame Rate", comment: "")
    fpsPopUp.setContentHuggingPriority(.required, for: .horizontal)
    fpsPopUp.setContentCompressionResistancePriority(.required, for: .horizontal)
    populateFPSMenu(selectedFPS: 30)

    let centerTransportStack: NSStackView = NSStackView(views: [
      firstButton,
      prevButton,
      playBackwardButton,
      playForwardButton,
      nextButton,
      lastButton
    ])
    centerTransportStack.translatesAutoresizingMaskIntoConstraints = false
    centerTransportStack.orientation = .horizontal
    centerTransportStack.alignment = .centerY
    centerTransportStack.spacing = 10.0
    centerTransportStack.setCustomSpacing(14.0, after: prevButton)
    centerTransportStack.setCustomSpacing(14.0, after: playForwardButton)

    let transportRow: NSView = NSView()
    transportRow.translatesAutoresizingMaskIntoConstraints = false
    transportRow.addSubview(modeButton)
    transportRow.addSubview(centerTransportStack)
    transportRow.addSubview(fpsPopUp)

    NSLayoutConstraint.activate([
      transportRow.heightAnchor.constraint(equalToConstant: 26.0),
      modeButton.leadingAnchor.constraint(equalTo: transportRow.leadingAnchor),
      modeButton.centerYAnchor.constraint(equalTo: transportRow.centerYAnchor),
      centerTransportStack.centerXAnchor.constraint(equalTo: transportRow.centerXAnchor),
      centerTransportStack.centerYAnchor.constraint(equalTo: transportRow.centerYAnchor),
      centerTransportStack.leadingAnchor.constraint(greaterThanOrEqualTo: modeButton.trailingAnchor, constant: 8.0),
      fpsPopUp.trailingAnchor.constraint(equalTo: transportRow.trailingAnchor),
      fpsPopUp.centerYAnchor.constraint(equalTo: transportRow.centerYAnchor),
      fpsPopUp.leadingAnchor.constraint(greaterThanOrEqualTo: centerTransportStack.trailingAnchor, constant: 8.0)
    ])

    scrubberSlider.translatesAutoresizingMaskIntoConstraints = false
    scrubberSlider.controlSize = .small
    scrubberSlider.isContinuous = true
    scrubberSlider.target = self
    scrubberSlider.action = #selector(sliderChanged(_:))
    scrubberSlider.setContentHuggingPriority(.defaultLow, for: .horizontal)
    scrubberSlider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    let monoFont: NSFont = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .medium)
    frameField.translatesAutoresizingMaskIntoConstraints = false
    frameField.font = monoFont
    frameField.alignment = .right
    frameField.isBordered = false
    frameField.isBezeled = false
    frameField.drawsBackground = true
    frameField.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(0.45)
    frameField.focusRingType = .none
    frameField.wantsLayer = true
    frameField.layer?.cornerRadius = 4.0
    frameField.delegate = self
    frameField.toolTip = NSLocalizedString("Current Frame (type a number and press Return to jump)", comment: "")
    frameField.widthAnchor.constraint(equalToConstant: 42.0).isActive = true

    frameTotalLabel.translatesAutoresizingMaskIntoConstraints = false
    frameTotalLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .regular)
    frameTotalLabel.textColor = .secondaryLabelColor
    frameTotalLabel.setContentHuggingPriority(.required, for: .horizontal)
    frameTotalLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

    let scrubberRow: NSStackView = NSStackView(views: [
      scrubberSlider,
      frameField,
      frameTotalLabel
    ])
    scrubberRow.translatesAutoresizingMaskIntoConstraints = false
    scrubberRow.orientation = .horizontal
    scrubberRow.alignment = .centerY
    scrubberRow.spacing = 6.0
    scrubberRow.setCustomSpacing(3.0, after: frameField)

    let verticalStack: NSStackView = NSStackView(views: [transportRow, scrubberRow])
    verticalStack.translatesAutoresizingMaskIntoConstraints = false
    verticalStack.orientation = .vertical
    verticalStack.alignment = .leading
    verticalStack.spacing = 6.0

    cardContainer.addSubview(verticalStack)
    self.addSubview(cardContainer)
    NSLayoutConstraint.activate([
      cardContainer.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 8.0),
      cardContainer.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -20.0),
      cardContainer.topAnchor.constraint(equalTo: self.topAnchor, constant: 4.0),
      cardContainer.bottomAnchor.constraint(equalTo: self.bottomAnchor, constant: -4.0),
      verticalStack.leadingAnchor.constraint(equalTo: cardContainer.leadingAnchor, constant: 10.0),
      verticalStack.trailingAnchor.constraint(equalTo: cardContainer.trailingAnchor, constant: -10.0),
      verticalStack.topAnchor.constraint(equalTo: cardContainer.topAnchor, constant: 7.0),
      verticalStack.bottomAnchor.constraint(equalTo: cardContainer.bottomAnchor, constant: -7.0),
      transportRow.widthAnchor.constraint(equalTo: verticalStack.widthAnchor),
      scrubberRow.widthAnchor.constraint(equalTo: verticalStack.widthAnchor)
    ])
  }

  private func updateCardColors()
  {
    cardContainer.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.75).cgColor
    cardContainer.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.65).cgColor
  }

  override func viewDidChangeEffectiveAppearance()
  {
    super.viewDidChangeEffectiveAppearance()
    updateCardColors()
  }

  private func configureTransportButton(_ button: NSButton, symbol: String, pointSize: CGFloat, toolTip: String, action: Selector)
  {
    button.translatesAutoresizingMaskIntoConstraints = false
    button.bezelStyle = .regularSquare
    button.isBordered = false
    button.imagePosition = .imageOnly
    button.imageScaling = .scaleProportionallyDown
    button.setButtonType(.momentaryChange)
    button.target = self
    button.action = action
    button.toolTip = toolTip
    button.contentTintColor = .labelColor
    if let img: NSImage = makeSymbolImage(symbol, pointSize: pointSize, weight: .semibold)
    {
      button.image = img
    }
    NSLayoutConstraint.activate([
      button.widthAnchor.constraint(equalToConstant: 28.0),
      button.heightAnchor.constraint(equalToConstant: 26.0)
    ])
  }

  private func populateFPSMenu(selectedFPS: Int)
  {
    let clampedFPS: Int = max(1, selectedFPS)
    var values: [Int] = Self.presetFPSValues
    if !values.contains(clampedFPS)
    {
      values.append(clampedFPS)
      values.sort()
    }

    let currentTags: [Int] = fpsPopUp.itemArray.map { $0.tag }
    if currentTags != values
    {
      fpsPopUp.removeAllItems()
      for fps in values
      {
        fpsPopUp.addItem(withTitle: "\(fps) fps")
        fpsPopUp.lastItem?.tag = fps
      }
    }
    fpsPopUp.selectItem(withTag: clampedFPS)
  }

  private func makeSymbolImage(_ name: String, pointSize: CGFloat, weight: NSFont.Weight) -> NSImage?
  {
    let config: NSImage.SymbolConfiguration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
  }

  func update(frameIndex: Int, frameCount: Int, direction: MoviePlaybackDirection, mode: MoviePlaybackMode, fps: Int)
  {
    let hasMultipleFrames: Bool = frameCount > 1
    let safeCount: Int = max(1, frameCount)
    let clampedIndex: Int = min(max(0, frameIndex), safeCount - 1)
    self.frameCount = safeCount
    self.currentFrameIndex = clampedIndex

    firstButton.isEnabled = hasMultipleFrames
    prevButton.isEnabled = hasMultipleFrames
    playBackwardButton.isEnabled = hasMultipleFrames
    playForwardButton.isEnabled = hasMultipleFrames
    nextButton.isEnabled = hasMultipleFrames
    lastButton.isEnabled = hasMultipleFrames
    modeButton.isEnabled = hasMultipleFrames
    fpsPopUp.isEnabled = hasMultipleFrames
    scrubberSlider.isEnabled = hasMultipleFrames
    frameField.isEnabled = hasMultipleFrames

    scrubberSlider.minValue = 0.0
    scrubberSlider.maxValue = Double(max(1, safeCount - 1))
    scrubberSlider.integerValue = clampedIndex

    if !isEditingFrameField
    {
      frameField.stringValue = "\(clampedIndex + 1)"
    }
    frameTotalLabel.stringValue = "/ \(safeCount)"

    let inactiveIconColor: NSColor = hasMultipleFrames ? .labelColor : .disabledControlTextColor
    firstButton.contentTintColor = inactiveIconColor
    prevButton.contentTintColor = inactiveIconColor
    nextButton.contentTintColor = inactiveIconColor
    lastButton.contentTintColor = inactiveIconColor

    frameField.textColor = hasMultipleFrames ? .labelColor : .disabledControlTextColor
    frameTotalLabel.textColor = hasMultipleFrames ? .secondaryLabelColor : .disabledControlTextColor

    let isPlayingForward: Bool = hasMultipleFrames && (direction == .forward)
    let isPlayingBackward: Bool = hasMultipleFrames && (direction == .backward)

    playForwardButton.image = makeSymbolImage(isPlayingForward ? "pause.fill" : "play.fill", pointSize: 14.0, weight: .semibold)
    playForwardButton.contentTintColor = isPlayingForward ? .controlAccentColor : inactiveIconColor

    playBackwardButton.image = makeSymbolImage(isPlayingBackward ? "pause.fill" : "arrowtriangle.backward.fill", pointSize: 14.0, weight: .semibold)
    playBackwardButton.contentTintColor = isPlayingBackward ? .controlAccentColor : inactiveIconColor

    modeButton.image = makeSymbolImage(mode.symbolName, pointSize: 13.0, weight: .medium)
    modeButton.toolTip = mode.toolTipText
    modeButton.contentTintColor = hasMultipleFrames ? ((mode != .once) ? .controlAccentColor : .secondaryLabelColor) : .disabledControlTextColor

    populateFPSMenu(selectedFPS: fps)
  }

  // MARK: Actions
  // =====================================================================

  @objc private func firstClicked(_ sender: NSButton)
  {
    delegate?.moviePlayerGoToFirstFrame(self)
  }

  @objc private func prevClicked(_ sender: NSButton)
  {
    delegate?.moviePlayerStepBackward(self)
  }

  @objc private func playBackwardClicked(_ sender: NSButton)
  {
    delegate?.moviePlayerTogglePlayBackward(self)
  }

  @objc private func playForwardClicked(_ sender: NSButton)
  {
    delegate?.moviePlayerTogglePlayForward(self)
  }

  @objc private func nextClicked(_ sender: NSButton)
  {
    delegate?.moviePlayerStepForward(self)
  }

  @objc private func lastClicked(_ sender: NSButton)
  {
    delegate?.moviePlayerGoToLastFrame(self)
  }

  @objc private func sliderChanged(_ sender: NSSlider)
  {
    let index: Int = min(max(0, sender.integerValue), max(0, frameCount - 1))
    let isFinished: Bool = (NSApp.currentEvent?.type == .leftMouseUp)
    delegate?.moviePlayer(self, scrubToFrame: index, isFinished: isFinished)
  }

  @objc private func modeClicked(_ sender: NSButton)
  {
    delegate?.moviePlayerCyclePlaybackMode(self)
  }

  @objc private func fpsChanged(_ sender: NSPopUpButton)
  {
    let fps: Int = max(1, sender.selectedTag())
    delegate?.moviePlayer(self, didSelectFPS: fps)
  }

  // MARK: NSTextFieldDelegate (Jump to frame)
  // =====================================================================

  func controlTextDidBeginEditing(_ obj: Notification)
  {
    isEditingFrameField = true
  }

  func controlTextDidEndEditing(_ obj: Notification)
  {
    isEditingFrameField = false
    let parsed: Int = Int(frameField.stringValue.trimmingCharacters(in: .whitespaces)) ?? (currentFrameIndex + 1)
    let clampedZeroBased: Int = min(max(0, parsed - 1), max(0, frameCount - 1))
    frameField.stringValue = "\(clampedZeroBased + 1)"
    if clampedZeroBased != currentFrameIndex
    {
      delegate?.moviePlayer(self, jumpToFrame: clampedZeroBased)
    }
  }
}

/// Programmatic NSTableCellView wrapper for hosting MoviePlayerPanel inside StructureCameraDetailViewController.
final class MoviePlayerTableCellView: NSTableCellView
{
  static let cellIdentifier: NSUserInterfaceItemIdentifier = NSUserInterfaceItemIdentifier("CameraMoviePlaybackCell")

  let playerPanel: MoviePlayerPanel = MoviePlayerPanel(frame: .zero)

  override init(frame frameRect: NSRect)
  {
    super.init(frame: frameRect)
    self.identifier = Self.cellIdentifier
    playerPanel.translatesAutoresizingMaskIntoConstraints = false
    self.addSubview(playerPanel)
    NSLayoutConstraint.activate([
      playerPanel.leadingAnchor.constraint(equalTo: self.leadingAnchor),
      playerPanel.trailingAnchor.constraint(equalTo: self.trailingAnchor),
      playerPanel.topAnchor.constraint(equalTo: self.topAnchor),
      playerPanel.bottomAnchor.constraint(equalTo: self.bottomAnchor)
    ])
  }

  required init?(coder: NSCoder)
  {
    fatalError("init(coder:) has not been implemented")
  }
}
