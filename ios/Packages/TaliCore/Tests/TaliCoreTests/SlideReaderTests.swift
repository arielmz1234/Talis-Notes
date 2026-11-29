import Foundation
import Testing
@testable import TaliCore

/// The shared sample presentation (testdata/sample-deck, also read by Android's tests) read into
/// the slide model: placeholders take their layout's and master's places and styles, theme colours
/// and fonts resolve, bullets, numbers, a table, a chart and a turned group come through.
struct SlideReaderTests {
  static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../..").standardizedFileURL

  static func deck() throws -> PPT.Deck {
    PPT.Geometries.source = { try? Data(contentsOf: repo.appendingPathComponent("app/src/main/assets/pptx/presets.xml")) }
    let root = repo.appendingPathComponent("testdata/sample-deck")
    var zip = Zip.Writer()
    let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!
    for case let f as URL in files {
      var dir: ObjCBool = false
      guard FileManager.default.fileExists(atPath: f.path, isDirectory: &dir), !dir.boolValue else { continue }
      zip.add(String(f.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1)), try Data(contentsOf: f))
    }
    return try PPT.read(zip.finished())
  }

  @Test func readsSlidesAndSize() throws {
    let d = try Self.deck()
    #expect(d.slides.count == 3)
    #expect(abs(d.width - 960) < 0.01)
    #expect(abs(d.height - 540) < 0.01)
  }

  @Test func placeholdersInheritPlaceAndStyle() throws {
    let d = try Self.deck()
    let shapes = d.slides[0].elements.compactMap { if case .shape(let s) = $0 { s } else { nil } }
    let titleFound = shapes.first { $0.text?.paragraphs.first?.runs.first?.text == "Introduction to Statics" }
    let title = try #require(titleFound)
    // The master's title place (the slide and layout say nothing), its 44 pt and theme font and colour.
    #expect(abs(title.box.x - 66) < 0.1)
    let runFound = title.text?.paragraphs.first?.runs.first
    let run = try #require(runFound)
    #expect(run.size == 44)
    #expect(run.font == "Calibri Light")
    #expect(run.argb == 0xFF2E_2A5C)
    // The master's band is drawn under the slide's own shapes.
    #expect(d.slides[0].elements.contains { if case .shape(let s) = $0 { s.fill.color == 0xFF7A_4ED6 } else { false } })
  }

  @Test func bulletsLevelsAndRightToLeft() throws {
    let d = try Self.deck()
    let bodyFound = d.slides[0].elements.compactMap { if case .shape(let s) = $0, s.text?.paragraphs.count == 5 { s.text } else { nil } }.first
    let body = try #require(bodyFound)
    #expect(body.paragraphs[0].bullet?.text == "•")
    #expect(body.paragraphs[2].bullet?.glyph?.kind == .triRight)
    #expect(body.paragraphs[2].runs.first?.size == 24)
    let hebrew = body.paragraphs[4]
    #expect(hebrew.rtl)
    #expect(hebrew.align == .right)
    #expect(hebrew.bullet == nil)
    #expect(hebrew.runs.first?.font == "Arial")
  }

  @Test func numbersStylesShapesAndGroups() throws {
    let d = try Self.deck()
    let els = d.slides[1].elements
    let stepsFound = els.compactMap { if case .shape(let s) = $0, s.text?.paragraphs.count == 3 { s.text } else { nil } }.first
    let steps = try #require(stepsFound)
    #expect(steps.paragraphs.map { $0.bullet?.text } == ["1.", "2.", "3."])
    // A shape with only a style: filled with accent 1, its text white.
    let supportFound = els.compactMap { if case .shape(let s) = $0, s.text?.paragraphs.first?.runs.first?.text == "Support" { s } else { nil } }.first
    let support = try #require(supportFound)
    #expect(support.fill.color == 0xFF7A_4ED6)
    #expect(support.text?.paragraphs.first?.runs.first?.argb == 0xFFFF_FFFF)
    #expect(support.paths.count == 1)
    // The arrow's dash and head, the group's turn.
    #expect(els.contains { if case .shape(let s) = $0 { s.line?.tail?.kind == "triangle" && s.line?.dash != nil } else { false } })
    #expect(els.contains { if case .group(let b, let kids) = $0 { abs(b.rot + 10) < 0.01 && kids.count == 2 } else { false } })
  }

  @Test func tableAndChart() throws {
    let d = try Self.deck()
    let els = d.slides[2].elements
    let tableFound = els.compactMap { if case .table(let t) = $0 { t } else { nil } }.first
    let table = try #require(tableFound)
    #expect(table.rows.count == 4)
    #expect(table.columns.count == 3)
    // PowerPoint's default style (named, not kept in the file): the first row in accent 1, bold white text.
    #expect(table.rows[0].cells[0].fill.color == 0xFF7A_4ED6)
    #expect(table.rows[0].cells[0].text?.paragraphs.first?.runs.first?.bold == true)
    let chartFound = els.compactMap { if case .chart(_, let c) = $0 { c } else { nil } }.first
    let chart = try #require(chartFound)
    #expect(chart.kind == .bar)
    #expect(chart.series.count == 2)
    #expect(chart.categories == ["Steel", "Concrete", "Timber"])
    #expect(chart.series[1].values.compactMap { $0 } == [7.9, 16.1, 21.4])
    #expect(chart.legend == "b")
    // Its labels say only "show the value": PowerPoint reads the switches left out as on.
    #expect(chart.showValues && chart.showSeries && chart.showCategory && chart.labelKey)
    #expect(!chart.showPercent)
  }
}
