import Foundation

/// A slide deck, read and resolved (Android's `SlideModel.kt`; keep the two in step): every colour,
/// size and place worked out from the slide, its layout, its master and the theme, so drawing it
/// needs nothing else. Units are points (1/72 inch), y down.
extension PPT {
  public final class Deck: @unchecked Sendable {
    public let width: Double
    public let height: Double
    public let slides: [Slide]
    public let images: (String) -> Data?

    init(width: Double, height: Double, slides: [Slide], images: @escaping (String) -> Data?) {
      self.width = width
      self.height = height
      self.slides = slides
      self.images = images
    }
  }

  public struct Slide: Sendable {
    public let number: Int
    public let background: Fill
    public let elements: [El]
  }

  /// Where an element sits: its box, turned [rot] degrees clockwise about its middle.
  public struct Box: Sendable, Equatable {
    public var x: Double, y: Double, w: Double, h: Double
    public var rot: Double = 0
    public var flipH = false
    public var flipV = false
    public var cx: Double { x + w / 2 }
    public var cy: Double { y + h / 2 }
  }

  public indirect enum El: Sendable {
    case shape(Shape)
    case picture(Picture)
    case group(Box, [El])
    case table(Table)
    case chart(Box, Chart)

    public var box: Box {
      switch self {
      case .shape(let s): s.box
      case .picture(let p): p.box
      case .group(let b, _): b
      case .table(let t): t.box
      case .chart(let b, _): b
      }
    }
  }

  /// A shape: its outline pieces (in the box's own coordinates), fill, line and text. [textBox]:
  /// SmartArt's own place for the text, on the slide, with its own turn.
  public struct Shape: Sendable {
    public let box: Box
    public let paths: [GeoPath]
    public let fill: Fill
    public let line: Line?
    public let text: TextBody?
    public let shadow: Shadow?
    public let textRect: TextRect
    public let textBox: Box?
    public var effects: Effects? = nil
  }

  public struct Picture: Sendable {
    public let box: Box
    public let image: String
    public let crop: Crop
    public let clip: [GeoPath]?
    public let line: Line?
    public let alpha: Double
    public let recolor: Recolor?
    public let shadow: Shadow?
    public var effects: Effects? = nil
  }

  /// Duotone (dark to light between two colours), greyscale, brightness and contrast (-1...1).
  public struct Recolor: Sendable {
    public var duoDark: UInt32?
    public var duoLight: UInt32?
    public var grey = false
    public var bright = 0.0
    public var contrast = 0.0
  }

  public struct Table: Sendable {
    public let box: Box
    public let columns: [Double]
    public let rows: [TableRow]
  }

  public struct TableRow: Sendable {
    public let height: Double
    public let cells: [TableCell]
  }

  public struct TableCell: Sendable {
    public let text: TextBody?
    public let fill: Fill
    public let left: Line?, top: Line?, right: Line?, bottom: Line?
    public let span: Int
    public let rowSpan: Int
    public let covered: Bool
  }

  /// Fractions cut off each side of a picture.
  public struct Crop: Sendable {
    public var l = 0.0, t = 0.0, r = 0.0, b = 0.0
  }

  public enum PathCmd: Sendable {
    case move(Double, Double)
    case line(Double, Double)
    case cubic(Double, Double, Double, Double, Double, Double)
    case close
  }

  /// [shade]: drawn darker (< 0) or lighter (> 0) than the fill, for the sides of 3D presets.
  public struct GeoPath: Sendable {
    public let cmds: [PathCmd]
    public var filled = true
    public var stroked = true
    public var shade = 0.0

    public init(cmds: [PathCmd], filled: Bool = true, stroked: Bool = true, shade: Double = 0) {
      self.cmds = cmds
      self.filled = filled
      self.stroked = stroked
      self.shade = shade
    }
  }

  /// Where a shape's text goes, in the shape's own coordinates.
  public struct TextRect: Sendable {
    public let l: Double, t: Double, r: Double, b: Double
  }

  public struct Stop: Sendable {
    public let pos: Double
    public let argb: UInt32
  }

  public enum Fill: Sendable {
    case none
    case solid(UInt32)
    /// [angle]: degrees, the way colour runs; [scaled]: set in a square then stretched to the shape.
    case gradient(stops: [Stop], angle: Double, radial: Bool, focusX: Double, focusY: Double, scaled: Bool)
    case picture(image: String, crop: Crop, tile: Bool, alpha: Double, recolor: Recolor?)
    /// A two-colour pattern, shown as its colours mixed by how much of each it has.
    case pattern(fg: UInt32, bg: UInt32, share: Double)

    public var isNone: Bool { if case .none = self { true } else { false } }

    /// One colour standing for it (lines, legends).
    public var color: UInt32? {
      switch self {
      case .solid(let c): c
      case .gradient(let stops, _, _, _, _, _): stops.first?.argb
      case .pattern(let fg, _, _): fg
      default: nil
      }
    }
  }

  /// [dash]: on/off lengths in multiples of the width. [cap] 0 flat, 1 round, 2 square; [join] 0 round, 1 bevel, 2 miter.
  public struct Line: Sendable {
    public var width: Double
    public var fill: Fill
    public var dash: [Double]?
    public var cap = 0
    public var join = 0
    public var head: ArrowEnd?
    public var tail: ArrowEnd?
  }

  /// [kind]: triangle, stealth, arrow, diamond, oval; sizes 0 small, 1 medium, 2 large.
  public struct ArrowEnd: Sendable {
    public let kind: String
    public let w: Int
    public let len: Int
  }

  /// An outer shadow. [sx], [sy] (negative mirrors) and the skews [kx], [ky] (degrees) shape it
  /// about its anchor [align] (tl, t, tr, l, ctr, r, bl, b, br): PowerPoint's flattened "floor" shadows.
  public struct Shadow: Sendable {
    public let argb: UInt32
    public let blur: Double
    public let dx: Double
    public let dy: Double
    public var sx = 1.0
    public var sy = 1.0
    public var kx = 0.0
    public var ky = 0.0
    public var align = "b"
    /// Shaped in the shape's own frame (rotWithShape), else level on the slide.
    public var turns = true
    public var shaped: Bool { sx != 1 || sy != 1 || kx != 0 || ky != 0 }
  }

  /// PowerPoint's other effects on a shape or picture (Android's `Effects`): [softEdge] fades its
  /// edges out over that many points; [glow] a soft colour round it; [reflection] a mirrored copy
  /// under it, fading away.
  public struct Effects: Sendable {
    public var softEdge: Double = 0
    public var glow: Glow?
    public var reflection: Reflection?
  }

  public struct Glow: Sendable {
    public let argb: UInt32
    public let radius: Double
  }

  /// [startAlpha] at its top fading to [endAlpha] at [endPos] (0...1) of its height; [dist] below the
  /// shape; [scaleY] its height against the shape's.
  public struct Reflection: Sendable {
    public let startAlpha: Double
    public let endAlpha: Double
    public let endPos: Double
    public let dist: Double
    public let scaleY: Double
  }

  /// [anchor] 0 top, 1 middle, 2 bottom. [vert]: turned 90 or 270 degrees. Shrink on overflow:
  /// saved ([fontScale], [lineReduction]) or worked out when drawn ([autofit]).
  public struct TextBody: Sendable {
    public var insetL: Double, insetT: Double, insetR: Double, insetB: Double
    public var anchor: Int
    public var anchorCenter: Bool
    public var wrap: Bool
    public var vert: Int
    public var columns: Int
    public var paragraphs: [Para]
    public var upright = false
    public var fontScale = 1.0
    public var lineReduction = 0.0
    public var autofit = false
  }

  public enum Align: Sendable { case left, center, right, justify, distributed }

  /// Line spacing: a share of single spacing, or exact points.
  public struct Spacing: Sendable {
    public var pct: Double?
    public var pts: Double?

    public init(pct: Double? = nil, pts: Double? = nil) {
      self.pct = pct
      self.pts = pts
    }
  }

  public struct Para: Sendable {
    public var align: Align
    public var rtl: Bool
    public var marL: Double
    public var indent: Double
    public var lineSpacing: Spacing
    public var spaceBefore: Spacing
    public var spaceAfter: Spacing
    public var bullet: Bullet?
    public var runs: [Run]
    public var endSize: Double
    public var endFont: String
    public var tabs: [Double]
    public var defaultTab: Double
  }

  /// [glyph]: a symbol-font bullet drawn as a shape.
  public struct Bullet: Sendable {
    public var text: String
    public var argb: UInt32
    public var font: String?
    public var size: Double
    public var glyph: Symbols.Glyph?
  }

  public struct Run: Sendable {
    public var text: String
    public var size: Double
    public var bold: Bool
    public var italic: Bool
    public var underline: Bool
    public var strike: Bool
    public var argb: UInt32
    /// The font named in the file (after the theme's +mj/+mn names are looked up).
    public var font: String
    /// Raised (> 0) or lowered (< 0), as a share of the size.
    public var baseline: Double
    /// Extra space between letters, in points.
    public var spacing: Double
    public var highlight: UInt32?
    public var shadow: Shadow?
  }

  public enum ChartKind: Sendable { case bar, line, pie, doughnut, area, scatter, radar }

  /// A chart drawn from the numbers saved in the file.
  public struct Chart: Sendable {
    public let kind: ChartKind
    public let horizontal: Bool
    /// "clustered", "stacked", "percentStacked" or "standard".
    public let grouping: String
    public let categories: [String]
    public let series: [ChartSeries]
    public let title: TextBody?
    public let legend: String?
    public let showValues: Bool
    public let showPercent: Bool
    /// Data labels also naming the series or category, with a legend key, parts joined by
    /// [labelSeparator] (", " if nil).
    public var showSeries = false
    public var showCategory = false
    public var labelKey = false
    public var labelSeparator: String?
    public let holeSize: Double
    public let textArgb: UInt32
    public let textSize: Double
    public let font: String
    public let gridArgb: UInt32
    public let axisArgb: UInt32
    public let gapWidth: Double
    public let overlap: Double
    public let background: Fill
    public let plotBackground: Fill
    public let valueAxis: Bool
    public let categoryAxis: Bool
    public let gridLines: Bool
    public let numberFormat: String?
    public let markers: Bool
    public let smooth: Bool
    /// The chart area's outline, if any.
    public var border: Line? = nil
    /// The category axis's own label size, when it has one ([textSize] otherwise).
    public var categorySize: Double? = nil
    /// A 3D pie's view from above (degrees, rotX), its turn (rotY) and depth (share of the diameter); nil for a flat chart.
    public var tilt: Double? = nil
    public var turn = 0.0
    public var depth = 0.0
    /// The data labels' own colour and boldness, when their text properties give them.
    public var labelArgb: UInt32? = nil
    public var labelBold = false
  }

  public struct ChartSeries: Sendable {
    public let name: String
    public let values: [Double?]
    public let xValues: [Double?]?
    public let fill: Fill
    public let line: Line?
    public let pointFills: [Int: Fill]
  }
}
