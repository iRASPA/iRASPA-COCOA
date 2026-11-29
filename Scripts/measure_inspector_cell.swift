// Lay out an inspector cell on its own and report where its controls ended up.
//
// Positions are alignment rects rather than frames. Some controls draw outside the box Auto Layout
// gives them, a date picker reserving four transparent points above itself, and reading the frame
// would report that padding as an overflowing row when nothing is wrong.
//
// Interface Builder stores the frames it drew at design time and `ibtool` checks those, so a grid
// whose rows overlap or overflow only once Auto Layout runs passes every static check and still
// draws wrongly in the app. Loading the cell from its nib, giving it the width the inspector gives
// it, and asking Auto Layout to settle produces the frames the user would actually see.
//
// Run it over two nibs to compare a layout before and after a change.
//
//   swiftc -O Scripts/measure_inspector_cell.swift -o /tmp/measure_cell
//   /tmp/measure_cell /tmp/axescell_old.nib
//
import AppKit

let arguments: [String] = CommandLine.arguments
if arguments.count < 2
{
  print("usage: measure_inspector_cell <compiled.nib> [width]")
  exit(2)
}

let width: CGFloat = arguments.count > 2 ? CGFloat(Double(arguments[2]) ?? 523.0) : 523.0

// A compiled nib has to be reached through a bundle, so it is placed in a throwaway one.
let nibURL: URL = URL(fileURLWithPath: arguments[1])
let stagingURL: URL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cellharness.bundle")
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

guard let cell: NSView = objects?.compactMap({$0 as? NSTableCellView}).first else
{
  print("no cell view in the nib")
  exit(1)
}

// The inspector hands the cell a width and lets the height follow from the constraints, so the
// harness does the same rather than imposing a height that would hide an overflow.
cell.translatesAutoresizingMaskIntoConstraints = false
let host: NSView = NSView(frame: NSRect(x: 0.0, y: 0.0, width: width, height: 1000.0))
host.addSubview(cell)
NSLayoutConstraint.activate([
  cell.leadingAnchor.constraint(equalTo: host.leadingAnchor),
  cell.trailingAnchor.constraint(equalTo: host.trailingAnchor),
  cell.topAnchor.constraint(equalTo: host.topAnchor)])
host.layoutSubtreeIfNeeded()

print("cell height \(String(format: "%.1f", cell.fittingSize.height))")

func firstGrid(_ view: NSView) -> NSGridView?
{
  if let grid: NSGridView = view as? NSGridView {return grid}
  for subview in view.subviews
  {
    if let grid: NSGridView = firstGrid(subview) {return grid}
  }
  return nil
}

guard let grid: NSGridView = firstGrid(cell) else
{
  print("no grid view in the cell")
  exit(1)
}

/// What the control is, briefly, so a row of numbers can be read without cross-referencing ids.
func describe(_ view: NSView) -> String
{
  if let field: NSTextField = view as? NSTextField
  {
    return field.isEditable ? "field(\(field.stringValue))" : "label(\(field.stringValue))"
  }
  if view is NSColorWell {return "colour well"}
  if view is NSStepper {return "stepper"}
  if view is NSStackView {return "stack"}
  return String(describing: type(of: view))
}

// Reported in the grid's own coordinates, top downwards, which is how the inspector reads.
let gridHeight: CGFloat = grid.frame.height
print("grid \(String(format: "%.1f", grid.frame.width)) x \(String(format: "%.1f", gridHeight))")

// A view placed in a merged cell belongs to several rows at once, a separator running down the side
// of a group being the usual case. Its extent is not the extent of any one row, so counting it would
// make every row it touches look as though it reached from the top of the grid to the bottom.
var rowsOfView: [ObjectIdentifier: Int] = [:]
for rowIndex in 0..<grid.numberOfRows
{
  for columnIndex in 0..<grid.numberOfColumns
  {
    guard let content: NSView = grid.row(at: rowIndex).cell(at: columnIndex).contentView else {continue}
    rowsOfView[ObjectIdentifier(content), default: 0] += 1
  }
}

var previousBottom: CGFloat = -1.0
for rowIndex in 0..<grid.numberOfRows
{
  let row: NSGridRow = grid.row(at: rowIndex)
  var top: CGFloat = CGFloat.greatestFiniteMagnitude
  var bottom: CGFloat = -CGFloat.greatestFiniteMagnitude
  var parts: [String] = []

  for columnIndex in 0..<grid.numberOfColumns
  {
    guard let content: NSView = row.cell(at: columnIndex).contentView else {continue}
    let frame: NSRect = grid.convert(content.alignmentRect(forFrame: content.bounds), from: content)
    let fromTop: CGFloat = gridHeight - frame.maxY
    let spans: Bool = (rowsOfView[ObjectIdentifier(content)] ?? 1) > 1

    if !spans
    {
      top = min(top, fromTop)
      bottom = max(bottom, fromTop + frame.height)
    }
    parts.append("\(describe(content)) y=\(String(format: "%.1f", fromTop))..\(String(format: "%.1f", fromTop + frame.height))\(spans ? " (spans rows)" : "")")
  }

  if parts.isEmpty {continue}
  if top > bottom
  {
    print("row \(rowIndex): only spanning content")
    for part in parts {print("    \(part)")}
    continue
  }

  let overlap: String = (previousBottom > 0.0 && top < previousBottom - 0.5) ? "  OVERLAPS THE ROW ABOVE" : ""
  print("row \(rowIndex): \(String(format: "%.1f", top))..\(String(format: "%.1f", bottom))\(overlap)")
  for part in parts {print("    \(part)")}
  previousBottom = bottom
}

// Content reaching past the grid means the enclosing box will clip it, which is what a collapsed or
// over-tall row looks like from the outside.
if previousBottom > gridHeight + 0.5
{
  print("the last row ends \(String(format: "%.1f", previousBottom - gridHeight)) past the bottom of the grid")
}

// A picture of the cell, for the overlaps that are easier to see than to read off a list.
if arguments.count > 3
{
  let window: NSWindow = NSWindow(contentRect: cell.frame, styleMask: [NSWindow.StyleMask.borderless], backing: NSWindow.BackingStoreType.buffered, defer: false)
  window.contentView = host
  host.frame = NSRect(x: 0.0, y: 0.0, width: width, height: cell.fittingSize.height)
  host.layoutSubtreeIfNeeded()

  if let bitmap: NSBitmapImageRep = host.bitmapImageRepForCachingDisplay(in: host.bounds)
  {
    host.cacheDisplay(in: host.bounds, to: bitmap)
    try! bitmap.representation(using: NSBitmapImageRep.FileType.png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[3]))
    print("wrote \(arguments[3])")
  }
}
