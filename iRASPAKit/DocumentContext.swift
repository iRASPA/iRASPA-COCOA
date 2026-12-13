/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.

 Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
 documentation files (the "Software"), to deal in the Software without restriction.
 *************************************************************************************************************/

import Foundation
import SimulationKit

/// Process-wide document context so domain types do not call NSDocumentController.shared.
/// Tracks active viewers in a weak stack so closing one document falls back to any remaining open document.
public enum DocumentContext
{
  private final class WeakForceFieldViewer
  {
    weak var value: ForceFieldViewer?
    init(_ value: ForceFieldViewer) { self.value = value }
  }

  private static let lock: NSLock = NSLock()
  private static var viewerStack: [WeakForceFieldViewer] = []

  public static var forceFieldViewer: ForceFieldViewer?
  {
    get
    {
      lock.lock()
      defer { lock.unlock() }
      viewerStack.removeAll { $0.value == nil }
      return viewerStack.last?.value
    }
    set
    {
      lock.lock()
      defer { lock.unlock() }
      viewerStack.removeAll { $0.value == nil }
      if let viewer: ForceFieldViewer = newValue
      {
        viewerStack.removeAll { $0.value === viewer }
        viewerStack.append(WeakForceFieldViewer(viewer))
      }
      else
      {
        viewerStack.removeAll()
      }
    }
  }

  public static var forceFieldSets: SKForceFieldSets?
  {
    return forceFieldViewer?.forceFieldSets
  }
}
