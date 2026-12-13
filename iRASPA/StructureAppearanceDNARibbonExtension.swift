/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 *************************************************************************************************************/

import Cocoa
import RenderKit
import iRASPAKit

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
    let canDisplay: Bool = canDisplayDNARibbonValues
    let editable: Bool = dnaRibbonEditable(enabled)

    switch identifier
    {
    case "DNARibbonsRepresentationCell":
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

      bindDNARibbonBoolControl(view: view, tag: 8, value: renderDNA3PrimeArrow, canDisplay: canDisplay, editable: editable)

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

    case "DNARibbonsScalingCell":
      if let checkDrawRibbonsButton: NSButton = view.viewWithTag(1) as? NSButton
      {
        checkDrawRibbonsButton.isEnabled = false
        if canDisplay
        {
          checkDrawRibbonsButton.isEnabled = editable
          if let renderDrawRibbon: Bool = self.renderDNADrawRibbon
          {
            checkDrawRibbonsButton.allowsMixedState = false
            checkDrawRibbonsButton.state = renderDrawRibbon ? .on : .off
          }
          else
          {
            checkDrawRibbonsButton.allowsMixedState = true
            checkDrawRibbonsButton.state = .mixed
          }
        }
      }

      if let textFieldRibbonScaling: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldRibbonScaling.isEditable = false
        textFieldRibbonScaling.stringValue = ""
        if canDisplay
        {
          textFieldRibbonScaling.isEditable = editable
          if let scaleFactor = self.renderDNARibbonScaleFactor
          {
            textFieldRibbonScaling.doubleValue = scaleFactor
          }
          else
          {
            textFieldRibbonScaling.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }

      if let sliderRibbonScaling: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderRibbonScaling.isEnabled = false
        sliderRibbonScaling.minValue = 0.1
        sliderRibbonScaling.maxValue = 2.0
        if canDisplay
        {
          sliderRibbonScaling.isEnabled = editable
          if let scaleFactor = self.renderDNARibbonScaleFactor
          {
            sliderRibbonScaling.doubleValue = scaleFactor
          }
        }
      }

    case "DNARibbonsSelectionCell":
      bindDNARibbonSelectionCell(view: view, canDisplay: canDisplay, editable: editable)

    case "DNARibbonsHDRCell":
      bindDNARibbonHDRCell(view: view, canDisplay: canDisplay, editable: editable)

    case "DNARibbonsLightingCell":
      bindDNARibbonLightingCell(view: view, canDisplay: canDisplay, editable: editable)

    case "DNARibbonsVisualAppearanceGroup":
      disableRibbonAppearanceControls(in: view)

    default:
      break
    }
  }

  private func bindDNARibbonSelectionCell(view: NSTableCellView, canDisplay: Bool, editable: Bool)
  {
    if let popUpbuttonSelectionStyle: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton,
       let textFieldSelectionFrequency: NSTextField = view.viewWithTag(2) as? NSTextField,
       let textFieldSelectionDensity: NSTextField = view.viewWithTag(3) as? NSTextField
    {
      popUpbuttonSelectionStyle.isEditable = false
      textFieldSelectionFrequency.isEditable = false
      textFieldSelectionFrequency.stringValue = ""
      textFieldSelectionDensity.isEditable = false
      textFieldSelectionDensity.stringValue = ""
      if canDisplay
      {
        popUpbuttonSelectionStyle.isEditable = editable
        textFieldSelectionFrequency.isEditable = editable
        textFieldSelectionDensity.isEditable = editable

        if let selectionStyle: RKSelectionStyle = self.renderDNARibbonSelectionStyle
        {
          popUpbuttonSelectionStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
          popUpbuttonSelectionStyle.selectItem(at: selectionStyle.rawValue)
          if selectionStyle == .glow
          {
            textFieldSelectionFrequency.isEditable = false
            textFieldSelectionDensity.isEditable = false
          }
        }
        else
        {
          popUpbuttonSelectionStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          textFieldSelectionFrequency.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          textFieldSelectionDensity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
        }

        if let frequency = self.renderDNARibbonSelectionFrequency
        {
          textFieldSelectionFrequency.doubleValue = frequency
        }
        else
        {
          textFieldSelectionFrequency.stringValue = NSLocalizedString("Mult. Val.", comment: "")
        }

        if let density = self.renderDNARibbonSelectionDensity
        {
          textFieldSelectionDensity.doubleValue = density
        }
        else
        {
          textFieldSelectionDensity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
        }
      }
    }

    if let textFieldIntensity: NSTextField = view.viewWithTag(4) as? NSTextField
    {
      textFieldIntensity.isEditable = false
      textFieldIntensity.stringValue = ""
      if canDisplay
      {
        textFieldIntensity.isEditable = editable
        if let intensity = self.renderDNARibbonSelectionIntensity
        {
          textFieldIntensity.doubleValue = intensity
        }
        else
        {
          textFieldIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
        }
      }
    }

    if let sliderIntensity: NSSlider = view.viewWithTag(5) as? NSSlider
    {
      sliderIntensity.isEnabled = false
      sliderIntensity.minValue = 0.0
      sliderIntensity.maxValue = 1.0
      if canDisplay, let intensity = self.renderDNARibbonSelectionIntensity
      {
        sliderIntensity.isEnabled = editable
        sliderIntensity.doubleValue = intensity
      }
    }

    if let textFieldScaling: NSTextField = view.viewWithTag(6) as? NSTextField
    {
      textFieldScaling.isEditable = false
      textFieldScaling.stringValue = ""
      if canDisplay
      {
        textFieldScaling.isEditable = editable
        if let scaling = self.renderDNARibbonSelectionScaling
        {
          textFieldScaling.doubleValue = scaling
        }
        else
        {
          textFieldScaling.stringValue = NSLocalizedString("Multiple Values", comment: "")
        }
      }
    }

    if let sliderScaling: NSSlider = view.viewWithTag(7) as? NSSlider
    {
      sliderScaling.isEnabled = false
      sliderScaling.minValue = 1.0
      sliderScaling.maxValue = 2.0
      if canDisplay, let scaling = self.renderDNARibbonSelectionScaling
      {
        sliderScaling.isEnabled = editable
        sliderScaling.doubleValue = scaling
      }
    }
  }

  private func bindDNARibbonHDRCell(view: NSTableCellView, canDisplay: Bool, editable: Bool)
  {
    bindDNARibbonBoolControl(view: view, tag: 1, value: renderDNARibbonHDR, canDisplay: canDisplay, editable: editable)
    bindDNARibbonDoublePair(view: view, textTag: 2, sliderTag: 3, value: renderDNARibbonHDRExposure, sliderMin: 0.0, sliderMax: 3.0, canDisplay: canDisplay, editable: editable)
    bindDNARibbonDoublePair(view: view, textTag: 4, sliderTag: 5, value: renderDNARibbonHue, sliderMin: 0.0, sliderMax: 1.5, canDisplay: canDisplay, editable: editable)
    bindDNARibbonDoublePair(view: view, textTag: 6, sliderTag: 7, value: renderDNARibbonSaturation, sliderMin: 0.0, sliderMax: 1.5, canDisplay: canDisplay, editable: editable)
    bindDNARibbonDoublePair(view: view, textTag: 8, sliderTag: 9, value: renderDNARibbonValue, sliderMin: 0.0, sliderMax: 1.5, canDisplay: canDisplay, editable: editable)
  }

  private func bindDNARibbonLightingCell(view: NSTableCellView, canDisplay: Bool, editable: Bool)
  {
    bindDNARibbonBoolControl(view: view, tag: 1, value: renderDNARibbonAmbientOcclusion, canDisplay: canDisplay, editable: editable)
    bindDNARibbonDoublePair(view: view, textTag: 2, sliderTag: 3, value: renderDNARibbonAmbientIntensity, sliderMin: 0.0, sliderMax: 1.0, canDisplay: canDisplay, editable: editable, multipleShort: true)
    bindDNARibbonColorWell(view: view, tag: 4, value: renderDNARibbonAmbientColor, canDisplay: canDisplay, editable: editable)
    bindDNARibbonDoublePair(view: view, textTag: 5, sliderTag: 6, value: renderDNARibbonDiffuseIntensity, sliderMin: 0.0, sliderMax: 1.0, canDisplay: canDisplay, editable: editable, multipleShort: true)
    bindDNARibbonColorWell(view: view, tag: 7, value: renderDNARibbonDiffuseColor, canDisplay: canDisplay, editable: editable)
    bindDNARibbonDoublePair(view: view, textTag: 8, sliderTag: 9, value: renderDNARibbonSpecularIntensity, sliderMin: 0.0, sliderMax: 1.0, canDisplay: canDisplay, editable: editable, multipleShort: true)
    bindDNARibbonColorWell(view: view, tag: 10, value: renderDNARibbonSpecularColor, canDisplay: canDisplay, editable: editable)
    bindDNARibbonDoublePair(view: view, textTag: 11, sliderTag: 12, value: renderDNARibbonShininess, sliderMin: 0.1, sliderMax: 128.0, canDisplay: canDisplay, editable: editable, multipleShort: true)
  }

  private func bindDNARibbonBoolControl(view: NSTableCellView, tag: Int, value: Bool?, canDisplay: Bool, editable: Bool)
  {
    guard let button: NSButton = view.viewWithTag(tag) as? NSButton else { return }
    button.isEnabled = false
    guard canDisplay else { return }
    button.isEnabled = editable
    if let value = value
    {
      button.allowsMixedState = false
      button.state = value ? .on : .off
    }
    else
    {
      button.allowsMixedState = true
      button.state = .mixed
    }
  }

  private func bindDNARibbonDoublePair(view: NSTableCellView, textTag: Int, sliderTag: Int, value: Double?, sliderMin: Double, sliderMax: Double, canDisplay: Bool, editable: Bool, multipleShort: Bool = false)
  {
    let multipleLabel = multipleShort ? NSLocalizedString("Mult. V.", comment: "") : NSLocalizedString("Multiple Values", comment: "")
    if let textField: NSTextField = view.viewWithTag(textTag) as? NSTextField
    {
      textField.isEditable = false
      textField.stringValue = ""
      if canDisplay
      {
        textField.isEditable = editable
        if let value = value
        {
          textField.doubleValue = value
        }
        else
        {
          textField.stringValue = multipleLabel
        }
      }
    }
    if let slider: NSSlider = view.viewWithTag(sliderTag) as? NSSlider
    {
      slider.isEnabled = false
      slider.minValue = sliderMin
      slider.maxValue = sliderMax
      if canDisplay, let value = value
      {
        slider.isEnabled = editable
        slider.doubleValue = value
      }
    }
  }

  private func bindDNARibbonColorWell(view: NSTableCellView, tag: Int, value: NSColor?, canDisplay: Bool, editable: Bool)
  {
    guard let colorWell: NSColorWell = view.viewWithTag(tag) as? NSColorWell else { return }
    colorWell.isEnabled = false
    colorWell.color = NSColor.lightGray
    guard canDisplay else { return }
    colorWell.isEnabled = editable
    if let value = value
    {
      colorWell.color = value
    }
  }

  func applyDNARibbonMeshChanges(updateIdentifiers: [OutlineViewItem])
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
      if let editor = treeNode.object.dnaRibbonEditor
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

  private func dnaRibbonAppearanceDidChange(updateIdentifiers: [OutlineViewItem])
  {
    updateOutlineView(identifiers: updateIdentifiers)
  }

  func getDNABaseStyle() -> NucleicAcidBaseStyle?
  {
    let set: Set<NucleicAcidBaseStyle> = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.nucleicAcidBaseStyle })
    return set.count == 1 ? set.first : nil
  }

  func getDNABackboneStyle() -> NucleicAcidBackboneStyle?
  {
    let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.nucleicAcidBackboneStyle })
    return set.count == 1 ? set.first : nil
  }

  func getDNATraceMode() -> NucleicAcidTraceMode?
  {
    let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.nucleicAcidTraceMode })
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

  private func recheckDNARibbonRepresentationStyle()
  {
    iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.recheckRibbonRepresentationStyle() }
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

  var renderDNADrawRibbon: Bool?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.drawRibbon })
      return set.count == 1 ? set.first : nil
    }
    set(newValue)
    {
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.drawRibbon = newValue ?? true }
    }
  }

  var renderDNARibbonScaleFactor: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonScaleFactor })
      return set.count == 1 ? set.first : nil
    }
    set(newValue)
    {
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonScaleFactor = newValue ?? 1.0 }
    }
  }

  var renderDNARibbonScaleFactorCompleted: Double?
  {
    get { renderDNARibbonScaleFactor }
    set(newValue)
    {
      iRASPAObjects.forEach {
        $0.object.dnaRibbonEditor?.ribbonScaleFactor = newValue ?? 1.0
        $0.object.rkRibbonSource?.rebuildRibbonMesh()
      }
    }
  }

  var renderDNABackboneStyle: NucleicAcidBackboneStyle?
  {
    get { getDNABackboneStyle() }
    set(newValue)
    {
      guard let newValue = newValue else { return }
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.nucleicAcidBackboneStyle = newValue }
    }
  }

  var renderDNATraceMode: NucleicAcidTraceMode?
  {
    get { getDNATraceMode() }
    set(newValue)
    {
      guard let newValue = newValue else { return }
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.nucleicAcidTraceMode = newValue }
    }
  }

  var renderDNAOvalLength: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.nucleicAcidOvalLength })
      return set.count == 1 ? set.first : nil
    }
    set(newValue)
    {
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.nucleicAcidOvalLength = newValue ?? 0.2 }
    }
  }

  var renderDNAOvalWidth: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.nucleicAcidOvalWidth })
      return set.count == 1 ? set.first : nil
    }
    set(newValue)
    {
      iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.nucleicAcidOvalWidth = newValue ?? 0.2 }
    }
  }

  var renderDNARibbonSelectionStyle: RKSelectionStyle?
  {
    get
    {
      let set: Set<Int> = Set(iRASPAObjects.compactMap {
        guard $0.object.dnaRibbonEditor != nil else { return nil }
        return ($0.object as? AtomStructureEditor)?.atomSelectionStyle.rawValue
      })
      return set.count == 1 ? RKSelectionStyle(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      iRASPAObjects.forEach {
        guard $0.object.dnaRibbonEditor != nil else { return }
        ($0.object as? AtomStructureEditor)?.atomSelectionStyle = newValue ?? .WorleyNoise3D
      }
    }
  }

  var renderDNARibbonSelectionFrequency: Double?
  {
    get
    {
      let set: Set<Double> = Set(iRASPAObjects.compactMap {
        guard $0.object.dnaRibbonEditor != nil else { return nil }
        return ($0.object as? AtomStructureEditor)?.renderAtomSelectionFrequency
      })
      return set.count == 1 ? set.first : nil
    }
    set(newValue)
    {
      iRASPAObjects.forEach {
        guard $0.object.dnaRibbonEditor != nil else { return }
        ($0.object as? AtomStructureEditor)?.renderAtomSelectionFrequency = newValue ?? 4.0
      }
    }
  }

  var renderDNARibbonSelectionDensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(iRASPAObjects.compactMap {
        guard $0.object.dnaRibbonEditor != nil else { return nil }
        return ($0.object as? AtomStructureEditor)?.renderAtomSelectionDensity
      })
      return set.count == 1 ? set.first : nil
    }
    set(newValue)
    {
      iRASPAObjects.forEach {
        guard $0.object.dnaRibbonEditor != nil else { return }
        ($0.object as? AtomStructureEditor)?.renderAtomSelectionDensity = newValue ?? 4.0
      }
    }
  }

  var renderDNARibbonSelectionIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(iRASPAObjects.compactMap {
        guard $0.object.dnaRibbonEditor != nil else { return nil }
        return ($0.object as? AtomStructureEditor)?.atomSelectionIntensity
      })
      return set.count == 1 ? set.first : nil
    }
    set(newValue)
    {
      iRASPAObjects.forEach {
        guard $0.object.dnaRibbonEditor != nil else { return }
        ($0.object as? AtomStructureEditor)?.atomSelectionIntensity = newValue ?? 1.0
      }
    }
  }

  var renderDNARibbonSelectionScaling: Double?
  {
    get
    {
      let set: Set<Double> = Set(iRASPAObjects.compactMap {
        guard $0.object.dnaRibbonEditor != nil else { return nil }
        return ($0.object as? AtomStructureEditor)?.atomSelectionScaling
      })
      return set.count == 1 ? set.first : nil
    }
    set(newValue)
    {
      iRASPAObjects.forEach {
        guard $0.object.dnaRibbonEditor != nil else { return }
        ($0.object as? AtomStructureEditor)?.atomSelectionScaling = newValue ?? 1.0
      }
    }
  }

  var renderDNARibbonHDR: Bool?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonHDR })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonHDR = newValue ?? false } }
  }

  var renderDNARibbonHDRExposure: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonHDRExposure })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonHDRExposure = newValue ?? 1.5 } }
  }

  var renderDNARibbonHue: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonHue })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonHue = newValue ?? 1.0 } }
  }

  var renderDNARibbonSaturation: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonSaturation })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonSaturation = newValue ?? 1.0 } }
  }

  var renderDNARibbonValue: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonValue })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonValue = newValue ?? 1.0 } }
  }

  var renderDNARibbonAmbientOcclusion: Bool?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonAmbientOcclusion })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonAmbientOcclusion = newValue ?? true } }
  }

  var renderDNARibbonAmbientColor: NSColor?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonAmbientColor })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonAmbientColor = newValue ?? .white } }
  }

  var renderDNARibbonDiffuseColor: NSColor?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonDiffuseColor })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonDiffuseColor = newValue ?? .white } }
  }

  var renderDNARibbonSpecularColor: NSColor?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonSpecularColor })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonSpecularColor = newValue ?? .white } }
  }

  var renderDNARibbonAmbientIntensity: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonAmbientIntensity })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonAmbientIntensity = newValue ?? 0.2 } }
  }

  var renderDNARibbonDiffuseIntensity: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonDiffuseIntensity })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonDiffuseIntensity = newValue ?? 1.0 } }
  }

  var renderDNARibbonSpecularIntensity: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonSpecularIntensity })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonSpecularIntensity = newValue ?? 1.0 } }
  }

  var renderDNARibbonShininess: Double?
  {
    get
    {
      let set = Set(iRASPAObjects.compactMap { $0.object.dnaRibbonEditor?.ribbonShininess })
      return set.count == 1 ? set.first : nil
    }
    set(newValue) { iRASPAObjects.forEach { $0.object.dnaRibbonEditor?.ribbonShininess = newValue ?? 4.0 } }
  }

  // MARK: DNA ribbon IBActions

  private func performDNARibbonUniformEdit(sender: AnyObject, actionName: String, refreshCell: OutlineViewItem, recheckStyle: Bool = false, mutate: () -> Void)
  {
    guard proxyProject?.isEnabled == true else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    mutate()
    if recheckStyle
    {
      recheckDNARibbonRepresentationStyle()
      updateOutlineView(identifiers: [refreshCell, ribbonsDNACartoonCell])
    }
    else
    {
      updateOutlineView(identifiers: [refreshCell])
    }
    windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    windowController?.detailTabViewController?.renderViewController?.redraw()
    self.finishAppearanceUndo(before: before, for: sender, actionName: actionName)
  }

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
    updateOutlineView(identifiers: [ribbonsDNACartoonCell, ribbonsDNAHDRCell, ribbonsDNALightingCell])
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
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Edge Cueing", comment: ""), refreshCell: ribbonsDNACartoonCell, recheckStyle: true) {
      renderDNARibbonEdgeCueing = cueing
    }
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
  }

  @IBAction func toggleDrawDNARibbons(_ sender: NSButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    sender.allowsMixedState = false
    let drawRibbon = (sender.state == .on)
    renderDNADrawRibbon = drawRibbon
    if drawRibbon
    {
      for treeNode in iRASPAObjects
      {
        if let editor = treeNode.object.dnaRibbonEditor
        {
          editor.rebuildBackbone()
          editor.rebuildRibbonMesh()
        }
      }
    }
    updateOutlineView(identifiers: [ribbonsDNAScalingCell])
    windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
    windowController?.detailTabViewController?.renderViewController?.reloadVisibility()
    windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    windowController?.detailTabViewController?.renderViewController?.reloadData()
    if drawRibbon
    {
      windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
    }
    windowController?.detailTabViewController?.renderViewController?.redraw()
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Toggle DNA Ribbon", comment: ""))
  }

  @IBAction func changeDNARibbonScalingSlider(_ sender: NSSlider)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    renderDNARibbonScaleFactor = sender.doubleValue
    updateOutlineView(identifiers: [ribbonsDNAScalingCell])
    let eventType = NSApplication.shared.currentEvent?.type
    let startingDrag = (eventType == .leftMouseDown)
    let endingDrag = (eventType == .leftMouseUp || (eventType != .leftMouseDown && eventType != .leftMouseDragged))
    if startingDrag
    {
      windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
    }
    if endingDrag
    {
      windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
      applyDNARibbonMeshChanges(updateIdentifiers: [ribbonsDNAScalingCell])
    }
    windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    windowController?.detailTabViewController?.renderViewController?.redraw()
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Ribbon Scale", comment: ""))
  }

  @IBAction func changeDNARibbonScalingTextField(_ sender: NSTextField)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    renderDNARibbonScaleFactor = sender.doubleValue
    applyDNARibbonMeshChanges(updateIdentifiers: [ribbonsDNAScalingCell])
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Ribbon Scale", comment: ""))
  }

  @IBAction func changeDNABackboneStyle(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          let title = sender.titleOfSelectedItem,
          let style = NucleicAcidBackboneStyle.allSelectableCases.first(where: { $0.displayName == title })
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
          let title = sender.titleOfSelectedItem,
          let mode = NucleicAcidTraceMode.allSelectableCases.first(where: { $0.displayName == title })
    else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    renderDNATraceMode = mode
    applyDNARibbonBackboneChanges(updateIdentifiers: [ribbonsDNACartoonCell])
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Trace Mode", comment: ""))
  }

  @IBAction func changeDNAOvalLengthTextField(_ sender: NSTextField)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    renderDNAOvalLength = sender.doubleValue
    applyDNARibbonMeshChanges(updateIdentifiers: [ribbonsDNACartoonCell])
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Oval Length", comment: ""))
  }

  @IBAction func changeDNAOvalWidthTextField(_ sender: NSTextField)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    renderDNAOvalWidth = sender.doubleValue
    applyDNARibbonMeshChanges(updateIdentifiers: [ribbonsDNACartoonCell])
    windowController?.window?.makeFirstResponder(appearanceOutlineView)
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Change DNA Oval Width", comment: ""))
  }

  @IBAction func changeDNARibbonSelectionStyle(_ sender: NSPopUpButton)
  {
    guard let projectTreeNode = proxyProject, projectTreeNode.isEnabled,
          sender.titleOfSelectedItem != NSLocalizedString("Multiple Values", comment: ""),
          let selectionStyle = RKSelectionStyle(rawValue: sender.indexOfSelectedItem)
    else { return }
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Selection Style", comment: ""), refreshCell: ribbonsDNASelectionCell) {
      renderDNARibbonSelectionStyle = selectionStyle
    }
  }

  @IBAction func changeDNARibbonSelectionFrequencyTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Selection Frequency", comment: ""), refreshCell: ribbonsDNASelectionCell) {
      renderDNARibbonSelectionFrequency = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonSelectionDensityTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Selection Density", comment: ""), refreshCell: ribbonsDNASelectionCell) {
      renderDNARibbonSelectionDensity = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonSelectionIntensityLevelField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Selection Intensity", comment: ""), refreshCell: ribbonsDNASelectionCell) {
      renderDNARibbonSelectionIntensity = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonSelectionIntensityLevel(_ sender: NSSlider)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Selection Intensity", comment: ""), refreshCell: ribbonsDNASelectionCell) {
      renderDNARibbonSelectionIntensity = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonSelectionScalingTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Selection Scaling", comment: ""), refreshCell: ribbonsDNASelectionCell) {
      renderDNARibbonSelectionScaling = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonSelectionScalingSlider(_ sender: NSSlider)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Selection Scaling", comment: ""), refreshCell: ribbonsDNASelectionCell) {
      renderDNARibbonSelectionScaling = sender.doubleValue
    }
  }

  @IBAction func toggleDNARibbonHDR(_ sender: NSButton)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Toggle DNA Ribbon HDR", comment: ""), refreshCell: ribbonsDNAHDRCell, recheckStyle: true) {
      sender.allowsMixedState = false
      renderDNARibbonHDR = (sender.state == .on)
    }
  }

  @IBAction func changeDNARibbonHDRExposureTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Exposure", comment: ""), refreshCell: ribbonsDNAHDRCell, recheckStyle: true) {
      renderDNARibbonHDRExposure = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonExposureSlider(_ sender: NSSlider)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Exposure", comment: ""), refreshCell: ribbonsDNAHDRCell, recheckStyle: true) {
      renderDNARibbonHDRExposure = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonHueTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Hue", comment: ""), refreshCell: ribbonsDNAHDRCell, recheckStyle: true) {
      renderDNARibbonHue = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonHueSlider(_ sender: NSSlider)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Hue", comment: ""), refreshCell: ribbonsDNAHDRCell, recheckStyle: true) {
      renderDNARibbonHue = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonSaturationTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Saturation", comment: ""), refreshCell: ribbonsDNAHDRCell, recheckStyle: true) {
      renderDNARibbonSaturation = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonSaturationSlider(_ sender: NSSlider)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Saturation", comment: ""), refreshCell: ribbonsDNAHDRCell, recheckStyle: true) {
      renderDNARibbonSaturation = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonValueTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Value", comment: ""), refreshCell: ribbonsDNAHDRCell, recheckStyle: true) {
      renderDNARibbonValue = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonValueSlider(_ sender: NSSlider)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Value", comment: ""), refreshCell: ribbonsDNAHDRCell, recheckStyle: true) {
      renderDNARibbonValue = sender.doubleValue
    }
  }

  @IBAction func toggleDNARibbonAmbientOcclusion(_ sender: NSButton)
  {
    guard proxyProject?.isEnabled == true else { return }
    let before = self.captureAppearanceUndoIfNeeded(for: sender)
    sender.allowsMixedState = false
    renderDNARibbonAmbientOcclusion = (sender.state == .on)
    recheckDNARibbonRepresentationStyle()
    updateOutlineView(identifiers: [ribbonsDNALightingCell, ribbonsDNACartoonCell])
    windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
    windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    windowController?.detailTabViewController?.renderViewController?.reloadData()
    windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
    windowController?.detailTabViewController?.renderViewController?.redraw()
    self.finishAppearanceUndo(before: before, for: sender, actionName: NSLocalizedString("Toggle DNA Ribbon Ambient Occlusion", comment: ""))
  }

  @IBAction func changeDNARibbonAmbientTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Ambient Intensity", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonAmbientIntensity = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonAmbientIntensitySlider(_ sender: NSSlider)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Ambient Intensity", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonAmbientIntensity = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonAmbientColor(_ sender: NSColorWell)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Ambient Color", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonAmbientColor = sender.color
    }
  }

  @IBAction func changeDNARibbonDiffuseTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Diffuse Intensity", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonDiffuseIntensity = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonDiffuseIntensitySlider(_ sender: NSSlider)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Diffuse Intensity", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonDiffuseIntensity = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonDiffuseColor(_ sender: NSColorWell)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Diffuse Color", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonDiffuseColor = sender.color
    }
  }

  @IBAction func changeDNARibbonSpecularTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Specular Intensity", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonSpecularIntensity = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonSpecularIntensitySlider(_ sender: NSSlider)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Specular Intensity", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonSpecularIntensity = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonSpecularColor(_ sender: NSColorWell)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Specular Color", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonSpecularColor = sender.color
    }
  }

  @IBAction func changeDNARibbonShininessTextField(_ sender: NSTextField)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Shininess", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonShininess = sender.doubleValue
    }
  }

  @IBAction func changeDNARibbonShininessSlider(_ sender: NSSlider)
  {
    performDNARibbonUniformEdit(sender: sender, actionName: NSLocalizedString("Change DNA Ribbon Shininess", comment: ""), refreshCell: ribbonsDNALightingCell, recheckStyle: true) {
      renderDNARibbonShininess = sender.doubleValue
    }
  }
}
