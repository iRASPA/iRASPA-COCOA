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
import iRASPAKit
import RenderKit

extension RenderTabViewController: MoviePlayerPanelDelegate
{
  var hasMultiFrameMovie: Bool
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else
    {
      return false
    }
    return project.sceneList.totalMovieFrameCount > 1
  }

  func updateMoviePlayerUI()
  {
    let cameraVC: StructureCameraDetailViewController? = self.windowController?.detailTabViewController?.structureDetailTabViewController?.children
      .compactMap({ $0 as? StructureCameraDetailViewController })
      .first

    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else
    {
      if moviePlaybackTimer != nil
      {
        stopMoviePlayback(syncUI: false)
      }
      cameraVC?.updateMoviePlaybackControls(frameIndex: 0, frameCount: 0, direction: .paused, mode: moviePlaybackMode, fps: 30)
      return
    }

    let frameCount: Int = project.sceneList.totalMovieFrameCount
    if frameCount <= 1 && moviePlaybackTimer != nil
    {
      stopMoviePlayback(syncUI: false)
    }

    cameraVC?.updateMoviePlaybackControls(
      frameIndex: project.sceneList.currentMovieFrameIndex,
      frameCount: frameCount,
      direction: moviePlaybackDirection,
      mode: moviePlaybackMode,
      fps: project.numberOfFramesPerSecond
    )
  }

  // MARK: Playback Engine
  // =====================================================================

  func setMoviePlaying(_ playing: Bool)
  {
    if playing
    {
      startMoviePlayback(direction: lastMoviePlaybackDirection == .paused ? .forward : lastMoviePlaybackDirection)
    }
    else
    {
      stopMoviePlayback(syncUI: true)
    }
  }

  func toggleMoviePlayback()
  {
    if moviePlaybackDirection != .paused
    {
      stopMoviePlayback(syncUI: true)
    }
    else
    {
      startMoviePlayback(direction: lastMoviePlaybackDirection == .paused ? .forward : lastMoviePlaybackDirection)
    }
  }

  func startMoviePlayback(direction: MoviePlaybackDirection)
  {
    guard direction != .paused,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else
    {
      return
    }

    let frameCount: Int = project.sceneList.totalMovieFrameCount
    guard frameCount > 1 else { return }

    // If Play Once is at the boundary in the requested direction, wrap to the starting end first.
    if moviePlaybackMode == .once
    {
      let currentIndex: Int = project.sceneList.currentMovieFrameIndex
      if direction == .forward && currentIndex >= frameCount - 1
      {
        project.sceneList.synchronizeAllMovieFrames(to: 0)
        self.currentRenderViewController?.reloadMovieFrame()
        self.currentRenderViewController?.redraw()
      }
      else if direction == .backward && currentIndex <= 0
      {
        project.sceneList.synchronizeAllMovieFrames(to: frameCount - 1)
        self.currentRenderViewController?.reloadMovieFrame()
        self.currentRenderViewController?.redraw()
      }
    }

    cancelMoviePlaybackTimerOnly()
    moviePlaybackDirection = direction
    lastMoviePlaybackDirection = direction
    self.windowController?.isPlayingMovie = true

    scheduleMoviePlaybackTimer(fps: project.numberOfFramesPerSecond)
    updateMoviePlayerUI()
  }

  func stopMoviePlayback(syncUI: Bool = true)
  {
    let wasPlaying: Bool = (moviePlaybackTimer != nil || moviePlaybackDirection != .paused)
    cancelMoviePlaybackTimerOnly()
    moviePlaybackDirection = .paused
    self.windowController?.isPlayingMovie = false
    updateMoviePlayerUI()

    if syncUI && wasPlaying
    {
      reloadSequenceStrip()
      if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
      {
        self.windowController?.detailTabViewController?.structureDetailTabViewController?.syncMovieFrame(for: project, allTabs: true)
      }
    }
  }

  func syncMoviePlayerFPS()
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else
    {
      return
    }
    if moviePlaybackDirection != .paused
    {
      cancelMoviePlaybackTimerOnly()
      scheduleMoviePlaybackTimer(fps: project.numberOfFramesPerSecond)
    }
    updateMoviePlayerUI()
  }

  private func cancelMoviePlaybackTimerOnly()
  {
    moviePlaybackTimer?.setEventHandler(handler: nil)
    moviePlaybackTimer?.cancel()
    moviePlaybackTimer = nil
  }

  private func scheduleMoviePlaybackTimer(fps: Int)
  {
    let timer: DispatchSourceTimer = DispatchSource.makeTimerSource(queue: DispatchQueue.main)
    let interval: Double = 1.0 / Double(max(1, fps))
    timer.schedule(wallDeadline: DispatchWallTime.now() + interval, repeating: interval)
    timer.setEventHandler { [weak self] in
      self?.advanceMoviePlaybackTick()
    }
    moviePlaybackTimer = timer
    timer.resume()
  }

  private func advanceMoviePlaybackTick()
  {
    guard moviePlaybackDirection != .paused,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else
    {
      stopMoviePlayback(syncUI: false)
      return
    }

    let frameCount: Int = project.sceneList.totalMovieFrameCount
    guard frameCount > 1 else
    {
      stopMoviePlayback(syncUI: false)
      return
    }

    let currentIndex: Int = project.sceneList.currentMovieFrameIndex
    let delta: Int = moviePlaybackDirection.rawValue
    var nextIndex: Int = currentIndex + delta

    switch moviePlaybackMode
    {
    case .loop:
      if nextIndex >= frameCount
      {
        nextIndex = 0
      }
      else if nextIndex < 0
      {
        nextIndex = frameCount - 1
      }
    case .pingPong:
      if nextIndex >= frameCount
      {
        moviePlaybackDirection = .backward
        lastMoviePlaybackDirection = .backward
        nextIndex = max(0, frameCount - 2)
      }
      else if nextIndex < 0
      {
        moviePlaybackDirection = .forward
        lastMoviePlaybackDirection = .forward
        nextIndex = min(frameCount - 1, 1)
      }
    case .once:
      if nextIndex >= frameCount - 1 && delta > 0
      {
        project.sceneList.synchronizeAllMovieFrames(to: frameCount - 1)
        self.currentRenderViewController?.reloadMovieFrame()
        self.currentRenderViewController?.redraw()
        stopMoviePlayback(syncUI: true)
        return
      }
      else if nextIndex <= 0 && delta < 0
      {
        project.sceneList.synchronizeAllMovieFrames(to: 0)
        self.currentRenderViewController?.reloadMovieFrame()
        self.currentRenderViewController?.redraw()
        stopMoviePlayback(syncUI: true)
        return
      }
    }

    project.sceneList.synchronizeAllMovieFrames(to: nextIndex)
    self.currentRenderViewController?.reloadMovieFrame()
    self.currentRenderViewController?.redraw()
    updateMoviePlayerUI()
  }

  func seekToMovieFrame(_ index: Int, syncInspector: Bool = true)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else
    {
      return
    }
    let frameCount: Int = project.sceneList.totalMovieFrameCount
    guard frameCount > 0 else { return }

    let clamped: Int = min(max(0, index), frameCount - 1)
    project.sceneList.synchronizeAllMovieFrames(to: clamped)
    self.currentRenderViewController?.reloadMovieFrame()
    self.currentRenderViewController?.redraw()
    updateMoviePlayerUI()

    if syncInspector
    {
      reloadSequenceStrip()
      self.windowController?.detailTabViewController?.structureDetailTabViewController?.syncMovieFrame(for: project, allTabs: true)
    }
  }

  func stepMovieFrame(by delta: Int)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else
    {
      return
    }
    let frameCount: Int = project.sceneList.totalMovieFrameCount
    guard frameCount > 1 else { return }

    stopMoviePlayback(syncUI: false)

    let currentIndex: Int = project.sceneList.currentMovieFrameIndex
    var nextIndex: Int = currentIndex + delta
    if moviePlaybackMode == .loop
    {
      nextIndex = (nextIndex % frameCount + frameCount) % frameCount
    }
    else
    {
      nextIndex = min(max(0, nextIndex), frameCount - 1)
    }

    seekToMovieFrame(nextIndex, syncInspector: true)
  }

  func jumpToFirstMovieFrame()
  {
    stopMoviePlayback(syncUI: false)
    seekToMovieFrame(0, syncInspector: true)
  }

  func jumpToLastMovieFrame()
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else
    {
      return
    }
    let frameCount: Int = project.sceneList.totalMovieFrameCount
    guard frameCount > 0 else { return }
    stopMoviePlayback(syncUI: false)
    seekToMovieFrame(frameCount - 1, syncInspector: true)
  }

  // MARK: MoviePlayerPanelDelegate
  // =====================================================================

  func moviePlayerGoToFirstFrame(_ panel: MoviePlayerPanel)
  {
    jumpToFirstMovieFrame()
  }

  func moviePlayerStepBackward(_ panel: MoviePlayerPanel)
  {
    stepMovieFrame(by: -1)
  }

  func moviePlayerTogglePlayBackward(_ panel: MoviePlayerPanel)
  {
    if moviePlaybackDirection == .backward
    {
      stopMoviePlayback(syncUI: true)
    }
    else
    {
      startMoviePlayback(direction: .backward)
    }
  }

  func moviePlayerTogglePlayForward(_ panel: MoviePlayerPanel)
  {
    if moviePlaybackDirection == .forward
    {
      stopMoviePlayback(syncUI: true)
    }
    else
    {
      startMoviePlayback(direction: .forward)
    }
  }

  func moviePlayerStepForward(_ panel: MoviePlayerPanel)
  {
    stepMovieFrame(by: 1)
  }

  func moviePlayerGoToLastFrame(_ panel: MoviePlayerPanel)
  {
    jumpToLastMovieFrame()
  }

  func moviePlayer(_ panel: MoviePlayerPanel, scrubToFrame index: Int, isFinished: Bool)
  {
    if moviePlaybackDirection != .paused
    {
      stopMoviePlayback(syncUI: false)
    }
    seekToMovieFrame(index, syncInspector: isFinished)
  }

  func moviePlayer(_ panel: MoviePlayerPanel, jumpToFrame index: Int)
  {
    stopMoviePlayback(syncUI: false)
    seekToMovieFrame(index, syncInspector: true)
  }

  func moviePlayerCyclePlaybackMode(_ panel: MoviePlayerPanel)
  {
    moviePlaybackMode = moviePlaybackMode.next
    updateMoviePlayerUI()
  }

  func moviePlayer(_ panel: MoviePlayerPanel, didSelectFPS fps: Int)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else
    {
      return
    }
    let clampedFPS: Int = max(1, fps)
    guard project.numberOfFramesPerSecond != clampedFPS else { return }
    project.numberOfFramesPerSecond = clampedFPS
    project.isEdited = true
    self.proxyProject?.representedObject.isEdited = true
    syncMoviePlayerFPS()
    self.windowController?.detailTabViewController?.structureDetailTabViewController?.children
      .compactMap({ $0 as? StructureCameraDetailViewController })
      .first?.updateCameraMovieCell()
  }
}
