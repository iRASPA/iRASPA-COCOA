/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 *************************************************************************************************************/

import Cocoa
import RenderKit
import iRASPAKit

/// DNA/RNA-specific representation cell bindings and actions for the unified Ribbons section in the
/// Appearance Inspector. Shared Scaling, Selection, HDR, and Lighting controls live in
/// `StructureAppearanceDetailViewController` via `RibbonAppearanceEditor`.
extension StructureAppearanceDetailViewController
{
  private var hasDNARibbonEditors: Bool
  {
    return !iRASPAObjects.filter({ $0.object.dnaRibbonEditor != nil }).isEmpty
  }

  private func dnaRibbonEditable(_ enabled: Bool) -> Bool
  {
    return (proxyProject?.isEnabled ?? false) && enabled && hasDNARibbonEditors
  }

  private var canDisplayDNARibbonValues: Bool
  {
    return proxyProject != nil && hasDNARibbonEditors
  }

  func setPropertiesDNARibbonTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    guard identifier == "DNARibbonsRepresentationCell" else { return }

    let canDisplay: Bool = canDisplayDNARibbonValues
    let editable: Bool = dnaRibbonEditable(enabled)

    if let popUpButtonBaseStyle: iRASPAPopUpButton = view.viewWithTag(7) as? iRASPAPopUpButton
    {
      popUpButtonBaseStyle.removeAllItems()
      NucleicAcidBaseStyle.allCases.forEach { popUpButtonBaseStyle.addItem(withTitle: $0.displayName) }
      popUpButtonBaseStyle.isEditable = false
      if canDisplay
      {
        popUpButtonBaseStyle.isEditable = editable
        if let baseStyle: NucleicAcidBaseStyle = self.getDNABaseStyle()
        {
          popUpButtonBaseStyle.selectItem(withTitle: baseStyle.displayName)
        }
        else
        {
          popUpButtonBaseStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
        }
      }
    }

    if let popUpButtonBackboneStyle: iRASPAPopUpButton = view.viewWithTag(5) as? iRASPAPopUpButton
    {
      popUpButtonBackboneStyle.removeAllItems()
      NucleicAcidBackboneStyle.allSelectableCases.forEach { popUpButtonBackboneStyle.addItem(withTitle: $0.displayName) }
      popUpButtonBackboneStyle.isEditable = false
      if canDisplay
      {
        popUpButtonBackboneStyle.isEditable = editable
        if let backboneStyle: NucleicAcidBackboneStyle = self.getDNABackboneStyle()
        {
          popUpButtonBackboneStyle.selectItem(withTitle: backboneStyle.displayName)
        }
        else
        {
          popUpButtonBackboneStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
        }
      }
    }

    if let popUpButtonTraceMode: iRASPAPopUpButton = view.viewWithTag(4) as? iRASPAPopUpButton
    {
      popUpButtonTraceMode.removeAllItems()
      NucleicAcidTraceMode.allSelectableCases.forEach { popUpButtonTraceMode.addItem(withTitle: $0.displayName) }
      popUpButtonTraceMode.isEditable = false
      if canDisplay
      {
        popUpButtonTraceMode.isEditable = editable
        if let traceMode: NucleicAcidTraceMode = self.getDNATraceMode()
        {
          popUpButtonTraceMode.selectItem(withTitle: traceMode.displayName)
        }
        else
        {
          popUpButtonTraceMode.setTitle(NSLocalizedString("Multiple Values", comment: ""))
        }
      }
    }

    if let button3PrimeArrow: NSButton = view.viewWithTag(8) as? NSButton
    {
      button3PrimeArrow.isEnabled = false
      if canDisplay
      {
        button3PrimeArrow.isEnabled = editable
        if let showArrow: Bool = renderDNA3PrimeArrow
        {
          button3PrimeArrow.allowsMixedState = false
          button3PrimeArrow.state = showArrow ? .on : .off
        }
        else
        {
          button3PrimeArrow.allowsMixedState = true
          button3PrimeArrow.state = .mixed
        }
      }
    }

    if let popUpButtonRepresentationStyle: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton
    {
      popUpButtonRepresentationStyle.isEditable = false
      if canDisplay
      {
        popUpButtonRepresentationStyle.isEditable = editable
        if let representationStyle: ProteinRibbonRepresentationStyle = self.getDNARibbonRepresentationStyle()
        {
          popUpButtonRepresentationStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
          popUpButtonRepresentationStyle.removeItem(withTitle: "Custom")
          if representationStyle == .custom
          {
            popUpButtonRepresentationStyle.setTitle("Custom")
          }
          else
          {
            popUpButtonRepresentationStyle.selectItem(withTitle: representationStyle.displayName)
          }
        }
        else
        {
          popUpButtonRepresentationStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
        }
      }
    }

    if let popUpButtonColorSet: iRASPAPopUpButton = view.viewWithTag(2) as? iRASPAPopUpButton
    {
      popUpButtonColorSet.removeAllItems()
      DNARibbonColorSet.allCases.forEach { popUpButtonColorSet.addItem(withTitle: $0.displayName) }
      popUpButtonColorSet.isEditable = false
      if canDisplay
      {
        popUpButtonColorSet.isEditable = editable
        if let colorSet: DNARibbonColorSet = self.getDNARibbonColorSet()
        {
          popUpButtonColorSet.selectItem(withTitle: colorSet.displayName)
        }
        else
        {
          popUpButtonColorSet.setTitle(NSLocalizedString("Multiple Values", comment: ""))
        }
      }
    }

    if let popUpButtonEdgeCueing: iRASPAPopUpButton = view.viewWithTag(6) as? iRASPAPopUpButton
    {
      popUpButtonEdgeCueing.isEditable = false
      if canDisplay
      {
        popUpButtonEdgeCueing.isEditable = editable
        if let cueing: RKEdgeCueing = self.getDNARibbonEdgeCueing()
        {
          popUpButtonEdgeCueing.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
          popUpButtonEdgeCueing.selectItem(withTitle: cueing.displayName)
        }
        else
        {
          popUpButtonEdgeCueing.setTitle(NSLocalizedString("Multiple Values", comment: ""))
        }
      }
    }
  }

  private func applyDNARibbonMeshChanges(updateIdentifiers: [OutlineViewItem])
  {
    updateOutlineView(identifiers: updateIdentifiers)
    for treeNode in iRASPAObjects
    {
      treeNode.object.dnaRibbonEditor?.rebuildRibbonMesh()
    }
    windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
    windowController?.detailTabViewController?.renderViewController?.reloadData()
    windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
    windowController?.detailTabViewController?.renderViewController?.redraw()
  }

  private func applyDNARibbonBackboneChanges(updateIdentifiers: [OutlineViewItem])
  {
    updateOutlineView(identifiers: updateIdentifiers)
    for treeNode in iRASPAObjects
    {
      if let editor: DNARibbonStructureEditor = treeNode.object.dnaRibbonEditor
      {
        editor.rebuildBackbone()
        editor.rebuildRibbonMesh()
      }
    }
    windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
    windowController?.detailTabViewController?.renderViewController?.reloadData()
    windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
    windowController?.detailTabViewController?.renderViewController?.redraw()
  }

  // MARK: DNA ribbon representation getters/setters

  func getDNABaseStyle() -> NucleicAcidBaseStyle?
  {
    let set: Set<NucleicAcidBaseStyle> = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.nucleicAcidBaseStyle })
    return set.count == 1 ? set.first : nil
  }

  func getDNABackboneStyle() -> NucleicAcidBackboneStyle?
  {
    let set: Set<NucleicAcidBackboneStyle> = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.nucleicAcidBackboneStyle })
    return set.count == 1 ? set.first : nil
  }

  func getDNATraceMode() -> NucleicAcidTraceMode?
  {
    let set: Set<NucleicAcidTraceMode> = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.nucleicAcidTraceMode })
    return set.count == 1 ? set.first : nil
  }

  func getDNARibbonRepresentationStyle() -> ProteinRibbonRepresentationStyle?
  {
    let set: Set<ProteinRibbonRepresentationStyle> = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonRepresentationStyle })
    return set.count == 1 ? set.first : nil
  }

  func getDNARibbonColorSet() -> DNARibbonColorSet?
  {
    let set: Set<DNARibbonColorSet> = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonColorSet })
    return set.count == 1 ? set.first : nil
  }

  func getDNARibbonEdgeCueing() -> RKEdgeCueing?
  {
    let set: Set<RKEdgeCueing> = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonEdgeCueing })
    return set.count == 1 ? set.first : nil
  }

  var renderDNABaseStyle: NucleicAcidBaseStyle?
  {
    get { getDNABaseStyle() }
    set(newValue)
    {
      guard let newValue: NucleicAcidBaseStyle = newValue else { return }
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.nucleicAcidBaseStyle = newValue }
    }
  }

  var renderDNABackboneStyle: NucleicAcidBackboneStyle?
  {
    get { getDNABackboneStyle() }
    set(newValue)
    {
      guard let newValue: NucleicAcidBackboneStyle = newValue else { return }
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.nucleicAcidBackboneStyle = newValue }
    }
  }

  var renderDNATraceMode: NucleicAcidTraceMode?
  {
    get { getDNATraceMode() }
    set(newValue)
    {
      guard let newValue: NucleicAcidTraceMode = newValue else { return }
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.nucleicAcidTraceMode = newValue }
    }
  }

  var renderDNA3PrimeArrow: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.nucleicAcidShow3PrimeArrow })
      return set.count == 1 ? set.first : nil
    }
    set(newValue)
    {
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.nucleicAcidShow3PrimeArrow = newValue ?? true }
    }
  }

  var renderDNARibbonColorSet: DNARibbonColorSet?
  {
    get { getDNARibbonColorSet() }
    set(newValue)
    {
      guard let newValue: DNARibbonColorSet = newValue else { return }
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonColorSet = newValue }
    }
  }

  var renderDNARibbonEdgeCueing: RKEdgeCueing?
  {
    get { getDNARibbonEdgeCueing() }
    set(newValue)
    {
      guard let newValue: RKEdgeCueing = newValue else { return }
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonEdgeCueing = newValue }
    }
  }

  // MARK: DNA ribbon representation IBActions

  @IBAction func changeDNABaseStyle(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let title: String = sender.titleOfSelectedItem,
          let style: NucleicAcidBaseStyle = NucleicAcidBaseStyle.allCases.first(where: { $0.displayName == title })
    else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    renderDNABaseStyle = style
    applyDNARibbonMeshChanges(updateIdentifiers: [ribbonsDNACartoonCell])
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Base Style", comment: ""))
  }

  @IBAction func changeDNABackboneStyle(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let title: String = sender.titleOfSelectedItem,
          let style: NucleicAcidBackboneStyle = NucleicAcidBackboneStyle.allSelectableCases.first(where: { $0.displayName == title })
    else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    renderDNABackboneStyle = style
    applyDNARibbonMeshChanges(updateIdentifiers: [ribbonsDNACartoonCell])
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Backbone Style", comment: ""))
  }

  @IBAction func changeDNATraceMode(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let title: String = sender.titleOfSelectedItem,
          let mode: NucleicAcidTraceMode = NucleicAcidTraceMode.allSelectableCases.first(where: { $0.displayName == title })
    else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    renderDNATraceMode = mode
    applyDNARibbonBackboneChanges(updateIdentifiers: [ribbonsDNACartoonCell])
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Trace Mode", comment: ""))
  }

  @IBAction func toggleDNA3PrimeArrow(_ sender: NSButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    sender.allowsMixedState = false
    renderDNA3PrimeArrow = (sender.state == .on)
    applyDNARibbonMeshChanges(updateIdentifiers: [ribbonsDNACartoonCell])
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Toggle DNA 3' Direction Arrow", comment: ""))
  }

  @IBAction func changeDNARibbonRepresentationStyle(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let title: String = sender.titleOfSelectedItem,
          let style: ProteinRibbonRepresentationStyle = ProteinRibbonRepresentationStyle.allCases.first(where: { $0.displayName == title }),
          style != .custom
    else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.applyRibbonRepresentationStyle(style) }
    updateOutlineView(identifiers: [ribbonsDNACartoonCell, ribbonsHDRCell, ribbonsLightingCell])
    windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
    windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    windowController?.detailTabViewController?.renderViewController?.reloadData()
    windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
    windowController?.detailTabViewController?.renderViewController?.redraw()
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Ribbon Style", comment: ""))
  }

  @IBAction func changeDNARibbonColorSet(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let title: String = sender.titleOfSelectedItem,
          let colorSet: DNARibbonColorSet = DNARibbonColorSet.allCases.first(where: { $0.displayName == title })
    else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    renderDNARibbonColorSet = colorSet
    updateOutlineView(identifiers: [ribbonsDNACartoonCell])
    windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    windowController?.detailTabViewController?.renderViewController?.refreshSequenceStripFromInspector()
    windowController?.detailTabViewController?.renderViewController?.redraw()
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Color Set", comment: ""))
  }

  @IBAction func changeDNARibbonEdgeCueing(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let cueing: RKEdgeCueing = RKEdgeCueing.presets.first(where: { $0.displayName == sender.titleOfSelectedItem })
    else
    {
      updateOutlineView(identifiers: [ribbonsDNACartoonCell])
      return
    }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    renderDNARibbonEdgeCueing = cueing
    iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.recheckRibbonRepresentationStyle() }
    updateOutlineView(identifiers: [ribbonsDNACartoonCell])
    windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    windowController?.detailTabViewController?.renderViewController?.redraw()
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Edge Cueing", comment: ""))
  }

  // MARK: - Polymer Ribbon Inspector

  private var hasPolymerRibbonEditors: Bool
  {
    return !iRASPAObjects.filter({ $0.object.polymerRibbonEditor != nil }).isEmpty
  }

  private func polymerRibbonEditable(_ enabled: Bool) -> Bool
  {
    return (proxyProject?.isEnabled ?? false) && enabled && hasPolymerRibbonEditors
  }

  private var canDisplayPolymerRibbonValues: Bool
  {
    return proxyProject != nil && hasPolymerRibbonEditors
  }

  func setPropertiesPolymerRibbonTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    guard identifier == "PolymerRibbonsRepresentationCell" else { return }

    let canDisplay: Bool = canDisplayPolymerRibbonValues
    let editable: Bool = polymerRibbonEditable(enabled)

    if let popUpStyle: iRASPAPopUpButton = view.viewWithTag(7) as? iRASPAPopUpButton
    {
      popUpStyle.removeAllItems()
      PolymerRibbonStyle.allCases.forEach { popUpStyle.addItem(withTitle: $0.displayName) }
      popUpStyle.isEditable = false
      if canDisplay
      {
        popUpStyle.isEditable = editable
        if let style: PolymerRibbonStyle = getPolymerRibbonStyle()
        {
          popUpStyle.selectItem(withTitle: style.displayName)
        }
        else
        {
          popUpStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
        }
      }
    }

    if let popUpColorScheme: iRASPAPopUpButton = view.viewWithTag(2) as? iRASPAPopUpButton
    {
      popUpColorScheme.removeAllItems()
      PolymerRibbonColorScheme.allCases.forEach { popUpColorScheme.addItem(withTitle: $0.displayName) }
      popUpColorScheme.isEditable = false
      if canDisplay
      {
        popUpColorScheme.isEditable = editable
        if let scheme: PolymerRibbonColorScheme = getPolymerColorScheme()
        {
          popUpColorScheme.selectItem(withTitle: scheme.displayName)
        }
        else
        {
          popUpColorScheme.setTitle(NSLocalizedString("Multiple Values", comment: ""))
        }
      }
    }

    if let popUpRepStyle: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton
    {
      popUpRepStyle.isEditable = false
      if canDisplay
      {
        popUpRepStyle.isEditable = editable
        if let repStyle: ProteinRibbonRepresentationStyle = getPolymerRibbonRepresentationStyle()
        {
          popUpRepStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
          popUpRepStyle.removeItem(withTitle: "Custom")
          if repStyle == .custom
          {
            popUpRepStyle.setTitle("Custom")
          }
          else
          {
            popUpRepStyle.selectItem(withTitle: repStyle.displayName)
          }
        }
        else
        {
          popUpRepStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
        }
      }
    }

    if let popUpCueing: iRASPAPopUpButton = view.viewWithTag(6) as? iRASPAPopUpButton
    {
      popUpCueing.isEditable = false
      if canDisplay
      {
        popUpCueing.isEditable = editable
        if let cueing: RKEdgeCueing = getPolymerRibbonEdgeCueing()
        {
          popUpCueing.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
          popUpCueing.selectItem(withTitle: cueing.displayName)
        }
        else
        {
          popUpCueing.setTitle(NSLocalizedString("Multiple Values", comment: ""))
        }
      }
    }
  }

  private func applyPolymerRibbonMeshChanges(updateIdentifiers: [OutlineViewItem])
  {
    updateOutlineView(identifiers: updateIdentifiers)
    for treeNode in iRASPAObjects
    {
      treeNode.object.polymerRibbonEditor?.rebuildRibbonMesh()
    }
    windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
    windowController?.detailTabViewController?.renderViewController?.reloadData()
    windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
    windowController?.detailTabViewController?.renderViewController?.redraw()
  }

  func getPolymerRibbonStyle() -> PolymerRibbonStyle?
  {
    let set: Set<PolymerRibbonStyle> = Set(iRASPAObjects.compactMap { $0.object.polymerRibbonEditor?.polymerRibbonStyle })
    return set.count == 1 ? set.first : nil
  }

  func getPolymerColorScheme() -> PolymerRibbonColorScheme?
  {
    let set: Set<PolymerRibbonColorScheme> = Set(iRASPAObjects.compactMap { $0.object.polymerRibbonEditor?.polymerColorScheme })
    return set.count == 1 ? set.first : nil
  }

  func getPolymerRibbonRepresentationStyle() -> ProteinRibbonRepresentationStyle?
  {
    let set: Set<ProteinRibbonRepresentationStyle> = Set(iRASPAObjects.compactMap { $0.object.polymerRibbonEditor?.ribbonRepresentationStyle })
    return set.count == 1 ? set.first : nil
  }

  func getPolymerRibbonEdgeCueing() -> RKEdgeCueing?
  {
    let set: Set<RKEdgeCueing> = Set(iRASPAObjects.compactMap { $0.object.polymerRibbonEditor?.ribbonEdgeCueing })
    return set.count == 1 ? set.first : nil
  }

  @IBAction func changePolymerRibbonStyle(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let title: String = sender.titleOfSelectedItem,
          let style: PolymerRibbonStyle = PolymerRibbonStyle.allCases.first(where: { $0.displayName == title })
    else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    iRASPAObjects.forEach
    {
      $0.object.polymerRibbonEditor?.polymerRibbonStyle = style
      if style == .tacticity
      {
        $0.object.polymerRibbonEditor?.polymerColorScheme = .byTacticity
      }
    }
    applyPolymerRibbonMeshChanges(updateIdentifiers: [ribbonsPolymerCell])
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change Polymer Style", comment: ""))
  }

  @IBAction func changePolymerColorScheme(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let title: String = sender.titleOfSelectedItem,
          let scheme: PolymerRibbonColorScheme = PolymerRibbonColorScheme.allCases.first(where: { $0.displayName == title })
    else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    iRASPAObjects.forEach { $0.object.polymerRibbonEditor?.polymerColorScheme = scheme }
    applyPolymerRibbonMeshChanges(updateIdentifiers: [ribbonsPolymerCell])
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change Polymer Color Scheme", comment: ""))
  }

  @IBAction func changePolymerRibbonRepresentationStyle(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let title: String = sender.titleOfSelectedItem,
          let style: ProteinRibbonRepresentationStyle = ProteinRibbonRepresentationStyle.allCases.first(where: { $0.displayName == title }),
          style != .custom
    else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    iRASPAObjects.forEach { $0.object.polymerRibbonEditor?.applyRibbonRepresentationStyle(style) }
    updateOutlineView(identifiers: [ribbonsPolymerCell, ribbonsHDRCell, ribbonsLightingCell])
    windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
    windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    windowController?.detailTabViewController?.renderViewController?.reloadData()
    windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
    windowController?.detailTabViewController?.renderViewController?.redraw()
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change Polymer Ribbon Style", comment: ""))
  }

  @IBAction func changePolymerRibbonEdgeCueing(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let cueing: RKEdgeCueing = RKEdgeCueing.presets.first(where: { $0.displayName == sender.titleOfSelectedItem })
    else
    {
      updateOutlineView(identifiers: [ribbonsPolymerCell])
      return
    }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    iRASPAObjects.forEach
    {
      $0.object.polymerRibbonEditor?.ribbonEdgeCueing = cueing
      $0.object.polymerRibbonEditor?.recheckRibbonRepresentationStyle()
    }
    updateOutlineView(identifiers: [ribbonsPolymerCell])
    windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    windowController?.detailTabViewController?.renderViewController?.redraw()
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change Polymer Edge Cueing", comment: ""))
  }
}
