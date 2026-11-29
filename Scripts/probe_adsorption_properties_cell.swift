// Lay out the Volumetric Data properties inspector cell and report what the user would see.
//
// The cell is one NSGridView, so Interface Builder's static checks only look at the frames it drew
// at design time. A row that collapses, a merged separator that comes out vertical, or a control
// that ends up in the wrong column all pass `ibtool` and still draw wrongly in the app. Loading the
// cell and letting Auto Layout settle at the width the inspector gives it reports the real geometry.
//
//   python3 Scripts/measure_inspector_cell.py iRASPA/Base.lproj/StructureAppearanceDetail.storyboard \
//       AdsorptionPropertiesCell /tmp/adsorptionproperties.xib
//   ibtool --compile /tmp/adsorptionproperties.nib /tmp/adsorptionproperties.xib
//   swiftc -O Scripts/probe_adsorption_properties_cell.swift -o /tmp/probe_adsorption
//   /tmp/probe_adsorption /tmp/adsorptionproperties.nib 486 /tmp/adsorptionproperties.png
//
import AppKit

let arguments: [String] = CommandLine.arguments
if arguments.count < 2
{
  print("usage: probe_adsorption_properties_cell <compiled.nib> [width] [screenshot.png]")
  exit(2)
}

let width: CGFloat = arguments.count > 2 ? CGFloat(Double(arguments[2]) ?? 486.0) : 486.0

// A compiled nib has to be reached through a bundle, so it is placed in a throwaway one.
let nibURL: URL = URL(fileURLWithPath: arguments[1])
let stagingURL: URL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("adsorptionharness.bundle")
try? FileManager.default.removeItem(at: stagingURL)
try! FileManager.default.createDirectory(at: stagingURL, withIntermediateDirectories: true)
try! FileManager.default.copyItem(at: nibURL, to: stagingURL.appendingPathComponent("cell.nib"))

let application: NSApplication = NSApplication.shared
application.setActivationPolicy(NSApplication.ActivationPolicy.prohibited)

var objects: NSArray? = nil
let bundle: Bundle = Bundle(url: stagingURL)!
let nib: NSNib = NSNib(nibNamed: "cell", bundle: bundle)!
if !nib.instantiate(withOwner: nil, topLevelObjects: &objects)
{
  print("the nib would not instantiate")
  exit(1)
}

guard let cell: NSTableCellView = objects?.compactMap({$0 as? NSTableCellView}).first else
{
  print("no cell view in the nib")
  exit(1)
}

// The inspector hands the cell a width and lets the height follow from the constraints, so the
// harness does the same rather than imposing a height that would hide an overflow.
cell.translatesAutoresizingMaskIntoConstraints = false
let host: NSView = NSView(frame: NSRect(x: 0.0, y: 0.0, width: width, height: 900.0))
host.addSubview(cell)
NSLayoutConstraint.activate([
  cell.leadingAnchor.constraint(equalTo: host.leadingAnchor),
  cell.trailingAnchor.constraint(equalTo: host.trailingAnchor),
  cell.topAnchor.constraint(equalTo: host.topAnchor)])

host.layoutSubtreeIfNeeded()
let height: CGFloat = cell.fittingSize.height
host.frame = NSRect(x: 0.0, y: 0.0, width: width, height: height)
host.layoutSubtreeIfNeeded()

print("cell height \(String(format: "%.1f", height))")

func describe(_ view: NSView) -> String
{
  if let box: NSBox = view as? NSBox
  {
    let orientation: String = box.frame.width > box.frame.height ? "horizontal" : "vertical"
    return "separator(\(orientation))"
  }
  if let button: NSButton = view as? NSButton
  {
    let kind: String = button.allowsMixedState || button is NSPopUpButton ? "popup" : "check"
    return "\(kind)(\(button.title))"
  }
  if let popUp: NSPopUpButton = view as? NSPopUpButton {return "popup(\(popUp.title))"}
  if let slider: NSSlider = view as? NSSlider {return "slider(\(String(format: "%.2f", slider.doubleValue)))"}
  if let field: NSTextField = view as? NSTextField
  {
    return field.isEditable ? "field(\(field.stringValue))" : "label(\(field.stringValue))"
  }
  return String(describing: type(of: view))
}

guard let grid: NSGridView = cell.subviews.first?.subviews.compactMap({$0 as? NSGridView}).first else
{
  print("no grid view in the cell")
  exit(1)
}

// Reported top downwards, which is how the inspector reads.
print("grid \(grid.numberOfRows) rows x \(grid.numberOfColumns) columns")
for rowIndex in 0..<grid.numberOfRows
{
  var descriptions: [String] = []
  for columnIndex in 0..<grid.numberOfColumns
  {
    let content: NSView? = grid.cell(atColumnIndex: columnIndex, rowIndex: rowIndex).contentView
    guard let content = content else {continue}
    let frame: NSRect = content.convert(content.bounds, to: cell)
    let fromTop: CGFloat = height - frame.maxY
    descriptions.append("\(describe(content)) x=\(String(format: "%.0f", frame.minX))..\(String(format: "%.0f", frame.maxX)) y=\(String(format: "%.0f", fromTop))..\(String(format: "%.0f", fromTop + frame.height))")
  }
  print("  row \(rowIndex): \(descriptions.joined(separator: ", "))")
}

// An ambiguous cell is the failure this harness exists to catch: it lays out differently every time
// the inspector reloads the row.
func ambiguous(_ view: NSView) -> [NSView]
{
  var found: [NSView] = view.hasAmbiguousLayout ? [view] : []
  for subview in view.subviews {found += ambiguous(subview)}
  return found
}

let unstable: [NSView] = ambiguous(cell)
if unstable.isEmpty
{
  print("no ambiguous layout")
}
else
{
  for view in unstable {print("AMBIGUOUS LAYOUT: \(describe(view))")}
}

// A picture of the cell, for what is easier to see than to read off a list.
if arguments.count > 3
{
  let window: NSWindow = NSWindow(contentRect: host.frame, styleMask: [NSWindow.StyleMask.borderless], backing: NSWindow.BackingStoreType.buffered, defer: false)
  window.contentView = host
  host.layoutSubtreeIfNeeded()

  if let bitmap: NSBitmapImageRep = host.bitmapImageRepForCachingDisplay(in: host.bounds)
  {
    host.cacheDisplay(in: host.bounds, to: bitmap)
    try! bitmap.representation(using: NSBitmapImageRep.FileType.png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[3]))
    print("wrote \(arguments[3])")
  }
}
