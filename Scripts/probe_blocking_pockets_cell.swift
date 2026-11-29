// Lay out the blocking-pockets inspector cell and report what the user would see.
//
// The cell holds a table-view inside a row of the outline-view, which is a shape none of the other
// inspector cells have. Interface Builder checks the frames it drew at design time, so a cell whose
// height is ambiguous, or whose table is squeezed to nothing once Auto Layout runs, passes every
// static check and still draws wrongly. Loading the cell, filling the table with a few pockets and
// letting Auto Layout settle gives the geometry the inspector would produce.
//
//   python3 Scripts/measure_inspector_cell.py iRASPA/Base.lproj/StructureCellDetail.storyboard \
//       BlockingPocketsCell /tmp/blockingpockets.xib
//   ibtool --compile /tmp/blockingpockets.nib /tmp/blockingpockets.xib
//   swiftc -O Scripts/probe_blocking_pockets_cell.swift -o /tmp/probe_pockets
//   /tmp/probe_pockets /tmp/blockingpockets.nib 486 /tmp/blockingpockets.png
//
import AppKit

/// Stands in for the view controller, which the harness cannot load.
final class PocketSource: NSObject, NSTableViewDataSource, NSTableViewDelegate
{
  let pockets: [SIMD4<Double>] = [SIMD4<Double>(0.5, 0.5, 0.5, 1.25),
                                  SIMD4<Double>(0.25, 0.75, 0.0, 2.5),
                                  SIMD4<Double>(0.125, 0.125, 0.875, 0.9)]

  func numberOfRows(in tableView: NSTableView) -> Int
  {
    return self.pockets.count
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
  {
    guard let columnIdentifier: String = tableColumn?.identifier.rawValue else {return nil}
    let pocket: SIMD4<Double> = self.pockets[row]

    let cellIdentifier: String
    var value: Double = 0.0
    switch columnIdentifier
    {
    case "blockingPocketIdColumn": cellIdentifier = "blockingPocketIdRow"; value = Double(row + 1)
    case "blockingPocketXColumn": cellIdentifier = "blockingPocketXRow"; value = pocket.x
    case "blockingPocketYColumn": cellIdentifier = "blockingPocketYRow"; value = pocket.y
    case "blockingPocketZColumn": cellIdentifier = "blockingPocketZRow"; value = pocket.z
    case "blockingPocketRadiusColumn": cellIdentifier = "blockingPocketRadiusRow"; value = pocket.w
    default: return nil
    }

    guard let view: NSTableCellView = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: cellIdentifier), owner: self) as? NSTableCellView,
          let textField: NSTextField = view.viewWithTag(10) as? NSTextField else {return nil}

    textField.isEditable = false
    if columnIdentifier == "blockingPocketIdColumn"
    {
      textField.integerValue = row + 1
    }
    else
    {
      textField.doubleValue = value
    }
    return view
  }
}

let arguments: [String] = CommandLine.arguments
if arguments.count < 2
{
  print("usage: probe_blocking_pockets_cell <compiled.nib> [width] [screenshot.png]")
  exit(2)
}

let width: CGFloat = arguments.count > 2 ? CGFloat(Double(arguments[2]) ?? 486.0) : 486.0

// A compiled nib has to be reached through a bundle, so it is placed in a throwaway one.
let nibURL: URL = URL(fileURLWithPath: arguments[1])
let stagingURL: URL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pocketharness.bundle")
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
let host: NSView = NSView(frame: NSRect(x: 0.0, y: 0.0, width: width, height: 600.0))
host.addSubview(cell)
NSLayoutConstraint.activate([
  cell.leadingAnchor.constraint(equalTo: host.leadingAnchor),
  cell.trailingAnchor.constraint(equalTo: host.trailingAnchor),
  cell.topAnchor.constraint(equalTo: host.topAnchor)])

let source: PocketSource = PocketSource()
guard let table: NSTableView = cell.viewWithTag(3) as? NSTableView else
{
  print("no table-view at tag 3, so the controller would not find it either")
  exit(1)
}
table.dataSource = source
table.delegate = source
table.reloadData()

host.layoutSubtreeIfNeeded()
let height: CGFloat = cell.fittingSize.height
host.frame = NSRect(x: 0.0, y: 0.0, width: width, height: height)
host.layoutSubtreeIfNeeded()

print("cell height \(String(format: "%.1f", height))")

func describe(_ view: NSView) -> String
{
  if let popup: NSPopUpButton = view as? NSPopUpButton {return "popup(\(popup.titleOfSelectedItem ?? ""))"}
  if let button: NSButton = view as? NSButton {return "button(\(button.title))"}
  if let field: NSTextField = view as? NSTextField
  {
    return field.isEditable ? "field(\(field.stringValue))" : "label(\(field.stringValue))"
  }
  if view is NSScrollView {return "scroll view"}
  if view is NSTableView {return "table view"}
  return String(describing: type(of: view))
}

// Reported top downwards, which is how the inspector reads.
for subview in cell.subviews
{
  let frame: NSRect = subview.frame
  let fromTop: CGFloat = height - frame.maxY
  print("  \(describe(subview)) x=\(String(format: "%.1f", frame.minX))..\(String(format: "%.1f", frame.maxX)) y=\(String(format: "%.1f", fromTop))..\(String(format: "%.1f", fromTop + frame.height))")
}

guard let popup: NSPopUpButton = cell.viewWithTag(4) as? NSPopUpButton else
{
  print("no probe-sphere popup at tag 4")
  exit(1)
}
guard cell.viewWithTag(5) as? NSButton != nil else
{
  print("no compute-button at tag 5")
  exit(1)
}
guard cell.viewWithTag(6) as? NSTextField != nil else
{
  print("no epsilon field at tag 6")
  exit(1)
}
guard cell.viewWithTag(7) as? NSTextField != nil else
{
  print("no sigma field at tag 7")
  exit(1)
}
print("probe popup '\(popup.titleOfSelectedItem ?? "")' with \(popup.numberOfItems) items")

print("table view \(String(format: "%.1f", table.frame.width)) x \(String(format: "%.1f", table.frame.height)), \(table.numberOfRows) rows, \(table.numberOfColumns) columns")
for columnIndex in 0..<table.numberOfColumns
{
  let column: NSTableColumn = table.tableColumns[columnIndex]
  let view: NSView? = table.view(atColumn: columnIndex, row: 0, makeIfNecessary: true)
  let contents: String = (view?.viewWithTag(10) as? NSTextField)?.stringValue ?? "<no view>"
  print("  \(column.identifier.rawValue) header '\(column.headerCell.stringValue)' row 0 shows '\(contents)'")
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
