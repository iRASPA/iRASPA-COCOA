import Cocoa
import simd

/// A pendant group for vinyl addition or a complete repeat with two connection
/// directions. Coordinates and twice the bond order come from GeneratePolymerLibrary.py.
struct PolymerTemplate: Decodable
{
  enum Kind: String, Decodable { case vinyl, amide, ester, diene, siloxane, sugar, thiol }
  enum Extra: String, Decodable { case H, C, CN, F, Cl }
  let family: String
  let name: String
  let code: String
  let kind: Kind
  let elements: [Int]
  let positions: [SIMD3<Double>]
  let bonds: [[Int]]
  let extra: Extra?
  let sites: Int?
  let michael: [PolymerTemplate]?
  let formula: String?
  let pathCount: Int?
  let exit: SIMD3<Double>?

  var valid: Bool
  {
    guard !elements.isEmpty, elements.count == positions.count,
          positions.allSatisfy({ simd_length($0).isFinite }),
          elements.allSatisfy({ [1,6,7,8,9,14,16,17,35].contains($0) }),
          bonds.allSatisfy({ edge in
            edge.count == 3 && elements.indices.contains(edge[0]) && elements.indices.contains(edge[1])
              && edge[0] != edge[1] && [2,3,4,6].contains(edge[2])
          }) else { return false }
    if kind == .vinyl { return extra != nil && (sites ?? 0) > 0 }
    guard let pathCount, pathCount >= 2, pathCount <= elements.count, let exit else { return false }
    return abs(simd_length(exit) - 1) < 1e-4
  }
}

extension PolymerRecipe
{
  // Preserve the original single-string recipe encoding, independent of list order.
  struct Monomer: Codable, Equatable, CaseIterable
  {
    let rawValue: String
    let code: String
    let family: String
    let template: PolymerTemplate?
    var formula: String?
    {
      switch self
      {
      case .ethylene: return "C2H4"
      case .propylene: return "C3H6"
      case .styrene: return "C8H8"
      case .vinylChloride: return "C2H3Cl"
      case .tetrafluoroethylene: return "C2F4"
      case .methylMethacrylate: return "C5H8O2"
      case .acrylonitrile: return "C3H3N"
      default: return template?.formula
      }
    }
    var title: String { "\(rawValue) (\(code))" }
    var kind: PolymerTemplate.Kind { template?.kind ?? .vinyl }
    var substituted: Bool
    {
      kind == .vinyl && self != .ethylene && self != .tetrafluoroethylene &&
        !["PIB","VDF","VDC"].contains(code)
    }
    var remainingSites: Int { (template?.sites ?? 1) - 1 }

    static let ethylene = Monomer("Ethylene", "PE", "Olefins")
    static let propylene = Monomer("Propylene", "PP", "Olefins")
    static let styrene = Monomer("Styrene", "PS", "Vinyls")
    static let vinylChloride = Monomer("Vinyl chloride", "PVC", "Vinyls")
    static let tetrafluoroethylene = Monomer("Tetrafluoroethylene", "PTFE", "Olefins")
    static let methylMethacrylate = Monomer("Methyl methacrylate", "PMMA", "Acrylics")
    static let acrylonitrile = Monomer("Acrylonitrile", "PAN", "Acrylics")
    static let originals: [Monomer] = [.ethylene, .propylene, .styrene, .vinylChloride, .tetrafluoroethylene,
                                      .methylMethacrylate, .acrylonitrile]

    static let allCases: [Monomer] = {
      guard let url = Bundle(for: PolymerBuilderViewController.self).url(forResource: "PolymerLibrary", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let templates = try? JSONDecoder().decode([PolymerTemplate].self, from: data) else { return originals }
      return originals + templates.filter(\.valid).map { Monomer($0.name, $0.code, $0.family, $0) }
    }()

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.rawValue == rhs.rawValue }

    init(_ name: String, _ code: String, _ family: String, _ template: PolymerTemplate? = nil)
    {
      rawValue = name
      self.code = code
      self.family = family
      self.template = template
    }

    init(from decoder: Decoder) throws
    {
      let container = try decoder.singleValueContainer()
      let name = try container.decode(String.self)
      guard let item = Self.allCases.first(where: { $0.rawValue == name }) else
      { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown monomer \(name)") }
      self = item
    }

    func encode(to encoder: Encoder) throws
    {
      var container = encoder.singleValueContainer()
      try container.encode(rawValue)
    }

    static func matching(_ text: String, family: String? = nil) -> [Self]
    {
      let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
      return allCases.filter { item in
        (family == nil || family == item.family) &&
          (query.isEmpty || item.title.localizedCaseInsensitiveContains(query) ||
            item.family.localizedCaseInsensitiveContains(query) ||
            item.formula?.localizedCaseInsensitiveContains(query) == true)
      }.sorted { a, b in
        let exactA = a.code.caseInsensitiveCompare(query) == .orderedSame
        let exactB = b.code.caseInsensitiveCompare(query) == .orderedSame
        if exactA != exactB { return exactA }
        return a.rawValue.localizedStandardCompare(b.rawValue) == .orderedAscending
      }
    }
  }
}

/// Both positions in a copolymer use the same library. The second picker
/// only offers repeats that can connect to the first one.
final class PolymerMonomerBrowser: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate
{
  typealias Monomer = PolymerRecipe.Monomer
  private let search = NSSearchField()
  private let families = Set(Monomer.allCases.map(\.family)).sorted()
  private let familyTable = NSTableView()
  private var grouped: [String: [Monomer]] = [:]
  private var updatingFamilies = false
  private let table = NSTableView()
  private let detail = NSTextField(labelWithString: "")
  private let total = NSTextField(labelWithString: "")
  private lazy var choose = NSButton(title: "Use Monomer", target: self, action: #selector(accept))
  private var matches: [Monomer] = []
  private let current: Monomer
  private let partner: Monomer?
  var picked: ((Monomer) -> Void)?

  init(current: Monomer, partner: Monomer?)
  {
    self.current = current
    self.partner = partner
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError("Programmatic monomer library") }

  override func loadView()
  {
    func list(_ table: NSTableView, label: String, columns: [(String, CGFloat)]) -> NSScrollView
    {
      let scroll = NSScrollView()
      scroll.hasVerticalScroller = true
      scroll.autohidesScrollers = true
      scroll.borderType = .bezelBorder
      scroll.documentView = table
      table.setAccessibilityLabel(label)
      table.style = .plain
      table.allowsMultipleSelection = false
      table.allowsColumnReordering = false
      table.rowHeight = 25
      for (title, width) in columns
      {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(title))
        column.title = title
        column.width = width
        table.addTableColumn(column)
      }
      table.delegate = self
      table.dataSource = self
      return scroll
    }
    let groups = list(familyTable, label: "Monomer families", columns: [("Family", 205), ("Count", 44)])
    familyTable.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
    familyTable.allowsColumnResizing = false
    let monomers = list(table, label: "Monomers and repeat units", columns: [("Code", 94), ("Monomer or repeat unit", 284)])
    table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    table.usesAlternatingRowBackgroundColors = true
    let lists = NSStackView(views: [groups, monomers])
    lists.alignment = .top
    groups.widthAnchor.constraint(equalToConstant: 266).isActive = true
    for scroll in [groups, monomers] { scroll.heightAnchor.constraint(equalToConstant: 284).isActive = true }
    table.target = self
    table.doubleAction = #selector(accept)
    search.placeholderString = "Search all families by name, code or formula"
    search.sendsSearchStringImmediately = true
    search.delegate = self
    search.target = self
    search.action = #selector(searchAction)
    choose.keyEquivalent = "\r"
    detail.font = .systemFont(ofSize: 11)
    detail.textColor = .secondaryLabelColor
    detail.lineBreakMode = .byTruncatingTail
    detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    total.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    let top = NSStackView(views: [search, total])
    let bottom = NSStackView(views: [detail,choose])
    let stack = NSStackView(views: [top, lists, bottom])
    stack.orientation = .vertical
    stack.spacing = 10
    stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
    for row in [top, lists, bottom] { row.widthAnchor.constraint(equalToConstant: 680).isActive = true }
    stack.frame.size = stack.fittingSize
    view = stack
    filter()
  }

  override func viewDidAppear()
  {
    super.viewDidAppear()
    view.window?.makeFirstResponder(search)
  }

  private func compatible(_ item: Monomer) -> Bool
  {
    guard let partner else { return true }
    return item.kind == partner.kind && item != partner
  }

  func controlTextDidChange(_ notification: Notification) { filter() }

  @objc private func searchAction()
  {
    if let event = NSApp.currentEvent, event.type == .keyDown, [36,76].contains(event.keyCode) { accept() }
  }

  private var selectedFamily: String?
  {
    let row = familyTable.selectedRow
    return families.indices.contains(row) ? families[row] : nil
  }

  private func filter()
  {
    // Search across families so an exact code can take the user straight
    // to the right group, even when another family was selected.
    let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    let results = Monomer.matching(query).filter(compatible)
    let preferred = selectedFamily ?? current.family
    grouped = Dictionary(grouping: results, by: \.family)
    let exact = results.first.flatMap { $0.code.caseInsensitiveCompare(query) == .orderedSame ? $0.family : nil }
    let family = exact ?? (grouped[preferred] != nil ? preferred : results.first?.family)
    total.stringValue = "\(results.count) " + (partner == nil ? "total" : "compatible")

    updatingFamilies = true
    familyTable.reloadData()
    if let family, let row = families.firstIndex(of: family)
    {
      familyTable.selectRowIndexes([row], byExtendingSelection: false)
      familyTable.scrollRowToVisible(row)
    }
    else { familyTable.deselectAll(nil) }
    updatingFamilies = false
    showFamily()
  }

  private func showFamily()
  {
    matches = selectedFamily.flatMap { grouped[$0] } ?? []
    table.reloadData()
    if matches.isEmpty { table.deselectAll(nil) }
    else
    {
      let row = search.stringValue.isEmpty ? matches.firstIndex(of: current) ?? 0 : 0
      table.selectRowIndexes([row], byExtendingSelection: false)
      table.scrollRowToVisible(row)
    }
    updateDetail()
  }

  func numberOfRows(in tableView: NSTableView) -> Int
  {
    tableView === familyTable ? families.count : matches.count
  }

  func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool
  {
    tableView !== familyTable || grouped[families[row]] != nil
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
  {
    guard let column = tableColumn else { return nil }
    let field = tableView.makeView(withIdentifier: column.identifier, owner: self) as? NSTextField ?? NSTextField(labelWithString: "")
    field.identifier = column.identifier
    field.lineBreakMode = .byTruncatingTail
    if tableView === familyTable
    {
      let family = families[row]
      let count = grouped[family]?.count ?? 0
      let isCount = column === familyTable.tableColumns[1]
      field.stringValue = isCount ? String(count) : family
      field.alignment = isCount ? .right : .left
      field.font = isCount ? .monospacedDigitSystemFont(ofSize: 11, weight: .medium) : .systemFont(ofSize: 12)
      field.textColor = count == 0 ? .disabledControlTextColor : isCount ? .secondaryLabelColor : .labelColor
      field.toolTip = family
    }
    else
    {
      guard matches.indices.contains(row) else { return nil }
      let item = matches[row]
      field.stringValue = column === table.tableColumns[0] ? item.code : item.rawValue
      field.toolTip = item.title
    }
    return field
  }

  func tableViewSelectionDidChange(_ notification: Notification)
  {
    guard !updatingFamilies else { return }
    if notification.object as? NSTableView === familyTable { showFamily() }
    else { updateDetail() }
  }

  private func updateDetail()
  {
    choose.isEnabled = matches.indices.contains(table.selectedRow)
    guard choose.isEnabled else
    {
      detail.stringValue = grouped.isEmpty ? "No matching monomers." : "Choose a family and monomer."
      detail.toolTip = nil
      return
    }
    let item = matches[table.selectedRow]
    let text: String
    if item.kind != .vinyl { text = "Finite chain · fixed repeat geometry" }
    else if item.remainingSites > 0 { text = "\(item.remainingSites) pendant C=C per unit · network available" }
    else { text = "Vinyl addition · finite or periodic" }
    detail.stringValue = (item.formula.map { $0 + "   ·   " } ?? "") + text
    detail.toolTip = detail.stringValue
  }

  @objc private func accept()
  {
    guard matches.indices.contains(table.selectedRow) else { return }
    picked?(matches[table.selectedRow])
  }
}
