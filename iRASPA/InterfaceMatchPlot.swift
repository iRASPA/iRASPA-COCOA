import Cocoa
import simd

struct InterfaceCandidate
{
  let match: InterfaceMatch
  let atoms: Int
  var strain: Double { 100 * max(match.substrateStrain, match.filmStrain) }
}

final class InterfaceMatchPlot: NSView
{
  private let candidates: [InterfaceCandidate]
  private let picker = NSPopUpButton()
  private let area = NSRect(x: 58, y: 82, width: 314, height: 154)
  var choose: ((InterfaceMatch) -> Void)?

  init(candidates: [InterfaceCandidate], selected: InterfaceMatch?)
  {
    self.candidates = candidates
    super.init(frame: NSRect(x: 0, y: 0, width: 406, height: 282))
    picker.frame = NSRect(x: 16, y: 12, width: 374, height: 26)
    for (index, item) in candidates.enumerated()
    {
      picker.addItem(withTitle: String(format: "%d    %d atoms    %.4f%% strain    %.3f° twist",
                                    index+1, item.atoms, item.strain, item.match.angle))
      if selected?.substrate.determinant.rounded() == item.match.substrate.determinant.rounded() { picker.selectItem(at: index) }
    }
    picker.target = self
    picker.action = #selector(selectMatch)
    addSubview(picker)
  }

  required init?(coder: NSCoder) { fatalError("Programmatic plot") }

  private var maximum: Double { max(0.001, candidates.map(\.strain).max() ?? 0) }
  private var count: Int { candidates.map(\.atoms).max() ?? 1 }

  private func point(_ item: InterfaceCandidate) -> NSPoint
  {
    NSPoint(x: area.minX + area.width * Double(item.atoms) / Double(count),
            y: area.minY + area.height * item.strain / maximum)
  }

  @objc private func selectMatch() { choose?(candidates[picker.indexOfSelectedItem].match) }

  override func mouseDown(with event: NSEvent)
  {
    let cursor = convert(event.locationInWindow, from: nil)
    func distance(_ i: Int) -> CGFloat
    {
      let p = point(candidates[i])
      return hypot(cursor.x - p.x, cursor.y - p.y)
    }
    if let i = candidates.indices.min(by: { distance($0) < distance($1) }), distance(i) < 11
    {
      picker.selectItem(at: i)
      selectMatch()
    }
  }

  override func draw(_ dirtyRect: NSRect)
  {
    func label(_ text: String, _ x: CGFloat, _ y: CGFloat)
    {
      (text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
    }
    label("Peak strain (%)   ·   Best match per substrate area", 20, 253)
    label("Atoms before overlap removal", 120, 44)
    for i in 0...4
    {
      let f = Double(i) / 4
      let y = area.minY + area.height * f
      NSColor.separatorColor.setStroke()
      NSBezierPath.strokeLine(from: NSPoint(x: area.minX, y: y), to: NSPoint(x: area.maxX, y: y))
      label(String(format: "%.3f", f * maximum), 9, y-7)
      label(String(Int((f * Double(count)).rounded())), area.minX + area.width * f - 6, 61)
    }
    for (i, item) in candidates.enumerated()
    {
      let p = point(item)
      let circle = NSBezierPath(ovalIn: NSRect(x: p.x-4, y: p.y-4, width: 8, height: 8))
      NSColor.controlAccentColor.setFill()
      circle.fill()
      if picker.indexOfSelectedItem == i
      {
        NSColor.labelColor.setStroke()
        NSBezierPath(ovalIn: circle.bounds.insetBy(dx: -3, dy: -3)).stroke()
      }
    }
  }
}
