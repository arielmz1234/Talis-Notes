import Accelerate
import Foundation

/// The small network that finds the symbols of a written function in a picture (`FunctionReader`). It
/// was trained for the app on made-up photos of handwritten functions and runs on the device itself:
/// nothing is sent anywhere. Its weights are `function-reader.bin` (a signed byte each, a scale for
/// every channel), the layers in the order they run.
///
/// Android has the same in `FunctionNet.kt`, with the same file: keep the two in step.
public struct FunctionNet: Sendable {
  /// Channels of [height] × [width] numbers, one channel after the other.
  struct Grid: Sendable {
    var channels: Int
    var height: Int
    var width: Int
    var values: [Float]
    var plane: Int { height * width }
  }

  /// For every [stride] pixels: how sure it is of each symbol (0..1), and where that symbol's sides, line and size are.
  struct Seen: Sendable {
    var symbols: Grid
    var places: Grid
  }

  private struct Layer: Sendable {
    var out: Int
    var inEach: Int
    var size: Int
    var stride: Int
    var groups: Int
    var bias: [Float]
    var weights: [Float]
  }

  static let stride = 4
  private static let blocks = [1, 3, 4, 3]

  /// The symbols it knows, in its own order.
  static let symbols: [String] = "0123456789xyeπfgh()+−×·÷/=√|!%°,.<>≤≥".map { String($0) } + ["frac", "sin", "cos", "tan", "cot", "sec", "csc", "ln", "log", "arc", "exp"]

  private let layers: [Layer]

  /// Nil when [data] isn't the reader's file.
  public init?(_ data: Data) {
    let bytes = [UInt8](data)
    var at = 0
    var whole = true
    func word() -> UInt32 {
      guard at + 4 <= bytes.count else {
        whole = false
        return 0
      }
      defer { at += 4 }
      return UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
    }
    guard word() == 0x3152_4654 else { return nil }
    var made: [Layer] = []
    for _ in 0..<Int(word()) {
      let n = (0..<5).map { _ in Int(word()) }
      guard whole else { return nil }
      let scale = (0..<n[0]).map { _ in Float(bitPattern: word()) }
      let bias = (0..<n[0]).map { _ in Float(bitPattern: word()) }
      let each = n[1] * n[2] * n[2]
      guard whole, at + n[0] * each <= bytes.count else { return nil }
      var weights = [Float](repeating: 0, count: n[0] * each)
      for i in weights.indices { weights[i] = Float(Int8(bitPattern: bytes[at + i])) * scale[i / each] }
      at += weights.count
      made.append(Layer(out: n[0], inEach: n[1], size: n[2], stride: n[3], groups: n[4], bias: bias, weights: weights))
    }
    layers = made
  }

  /// [ink] is 0 (paper) to 1; its sides must be multiples of 32.
  func look(_ ink: [Float], width: Int, height: Int) -> Seen {
    precondition(width % 32 == 0 && height % 32 == 0 && ink.count == width * height)
    var next = 0
    func conv(_ x: Grid, relu: Bool = true) -> Grid {
      defer { next += 1 }
      return Self.run(layers[next], x, relu)
    }
    /// Each channel by itself, then mixed, and added to what came in.
    func block(_ x: Grid, deep: Bool) -> Grid {
      var y = conv(conv(x, relu: false))
      if deep { y = conv(y, relu: false) }
      vDSP.add(x.values, y.values, result: &y.values)
      return y
    }

    var x = conv(conv(Grid(channels: 1, height: height, width: width, values: ink)))
    var kept: [Grid] = []
    for level in 0..<4 {
      if level > 0 { x = conv(conv(x, relu: false)) }
      for _ in 0..<Self.blocks[level] { x = block(x, deep: level > 0) }
      kept.append(x)
    }
    var y = conv(kept[3])
    for level in [2, 1, 0] {
      var side = conv(kept[level])
      Self.addDoubled(y, to: &side)
      y = block(side, deep: level > 0)
    }
    y = block(y, deep: false)
    var symbols = conv(conv(y), relu: false)
    let places = conv(conv(y), relu: false)
    for i in symbols.values.indices { symbols.values[i] = Float(1 / (1 + exp(-Double(symbols.values[i])))) }
    return Seen(symbols: symbols, places: places)
  }

  /// [small] at twice its size, added to [big].
  private static func addDoubled(_ small: Grid, to big: inout Grid) {
    let (w, h, sw, plane, splane) = (big.width, big.height, small.width, big.plane, small.plane)
    small.values.withUnsafeBufferPointer { s in
      big.values.withUnsafeMutableBufferPointer { b in
        for c in 0..<small.channels {
          for y in 0..<h {
            let from = c * splane + (y >> 1) * sw, to = c * plane + y * w
            for x in 0..<w { b[to + x] += s[from + (x >> 1)] }
          }
        }
      }
    }
  }

  private static func run(_ l: Layer, _ x: Grid, _ relu: Bool) -> Grid {
    let h = (x.height + l.stride - 1) / l.stride, w = (x.width + l.stride - 1) / l.stride
    let plane = h * w
    var out = [Float](repeating: 0, count: l.out * plane)
    out.withUnsafeMutableBufferPointer { o in
      x.values.withUnsafeBufferPointer { v in
        l.weights.withUnsafeBufferPointer { k in
          guard let o = o.baseAddress, let v = v.baseAddress, let k = k.baseAddress else { return }
          if l.size == 1 {
            // Mixing the channels is one product of two matrices.
            vDSP_mmul(k, 1, v, 1, o, 1, vDSP_Length(l.out), vDSP_Length(plane), vDSP_Length(l.inEach))
          } else {
            for c in 0..<l.out {
              for i in 0..<l.inEach {
                let channel = (l.groups == 1 ? 0 : c) + i
                spread(l, v + channel * x.plane, x.width, x.height, k + (c * l.inEach + i) * l.size * l.size, o + c * plane, h, w)
              }
            }
          }
          for c in 0..<l.out {
            let row = o + c * plane
            var b = l.bias[c]
            vDSP_vsadd(row, 1, &b, row, 1, vDSP_Length(plane))
            if relu {
              var zero: Float = 0
              vDSP_vthres(row, 1, &zero, row, 1, vDSP_Length(plane))
            }
          }
        }
      }
    }
    return Grid(channels: l.out, height: h, width: w, values: out)
  }

  /// One channel [x] under a square of weights [k], added to [v].
  private static func spread(_ l: Layer, _ x: UnsafePointer<Float>, _ xw: Int, _ xh: Int, _ k: UnsafePointer<Float>, _ v: UnsafeMutablePointer<Float>, _ h: Int, _ w: Int) {
    let half = l.size / 2, s = l.stride
    for ky in 0..<l.size {
      for kx in 0..<l.size {
        var weight = k[ky * l.size + kx]
        let dy = ky - half, dx = kx - half
        // The columns where this weight's pixel is inside the picture.
        let x0 = dx < 0 ? (-dx + s - 1) / s : 0
        let x1 = min(w, dx > 0 ? (xw - 1 - dx) / s + 1 : w)
        guard x1 > x0 else { continue }
        for y in 0..<h {
          let sy = y * s + dy
          guard sy >= 0, sy < xh else { continue }
          let to = v + y * w + x0
          vDSP_vsma(x + sy * xw + dx + x0 * s, vDSP_Stride(s), &weight, to, 1, to, 1, vDSP_Length(x1 - x0))
        }
      }
    }
  }
}
