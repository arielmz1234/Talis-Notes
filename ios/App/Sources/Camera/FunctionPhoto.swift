import PhotosUI
import SwiftUI
import TaliCore
import UIKit

/// Functions in the camera's and the library's pictures, read on the device with `FunctionReader`.
enum FunctionPictures {
  private static let reader: FunctionReader? = {
    guard let url = Bundle.main.url(forResource: "function-reader", withExtension: "bin"), let data = try? Data(contentsOf: url), let net = FunctionNet(data) else { return nil }
    return FunctionReader(net)
  }()

  /// What's written inside [crop] (parts of the picture), as the function card's text; nil when there's nothing it knows.
  static func read(_ picture: UIImage, _ crop: CGRect) -> String? { grey(picture, crop).flatMap { reader?.read($0) } }

  /// Where the writing nearest the middle is, with a little room round it, in parts of the picture.
  static func find(_ picture: UIImage) -> CGRect? {
    guard let g = grey(picture, CGRect(x: 0, y: 0, width: 1, height: 1)), let r = reader?.find(g) else { return nil }
    return CGRect(x: CGFloat(r.left), y: CGFloat(r.top), width: CGFloat(r.width), height: CGFloat(r.height))
  }

  private static func grey(_ picture: UIImage, _ crop: CGRect) -> Grey? {
    guard let whole = picture.cgImage else { return nil }
    let w = CGFloat(whole.width), h = CGFloat(whole.height)
    let part = CGRect(x: crop.minX * w, y: crop.minY * h, width: crop.width * w, height: crop.height * h).integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
    guard part.width >= 1, part.height >= 1, let cg = whole.cropping(to: part) else { return nil }
    var bytes = [UInt8](repeating: 255, count: cg.width * cg.height * 4)
    let drawn = bytes.withUnsafeMutableBytes { b -> Bool in
      guard
        let ctx = CGContext(
          data: b.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return false }
      ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
      return true
    }
    guard drawn else { return nil }
    var out = [Float](repeating: 0, count: cg.width * cg.height)
    bytes.withUnsafeBufferPointer { b in
      for i in out.indices { out[i] = 0.299 * Float(b[i * 4]) + 0.587 * Float(b[i * 4 + 1]) + 0.114 * Float(b[i * 4 + 2]) }
    }
    return Grey(out, cg.width, cg.height)
  }
}

/// What a function is read from: a picture to take now, or one chosen in the photo library.
enum FunctionSource: Identifiable {
  case camera
  case chosen(PhotosPickerItem)

  var id: String {
    switch self {
    case .camera: "camera"
    case .chosen: "chosen"
    }
  }
}

/// A function read from a picture, for the function card (Android's `FunctionPhoto`): taken with the
/// app's camera, or chosen in the photo library. The picture is always shown with a frame to crop it
/// by, so only the function is inside; the frame starts round the writing nearest the middle. What's
/// read shows beside it and follows the frame, and [onUse] gets it to put in the card, where anything
/// wrong can be fixed. It's all read on the device (`FunctionPictures`).
struct FunctionPhoto: View {
  var source: FunctionSource
  var onClose: () -> Void
  var onUse: (String) -> Void
  @State private var picture: UIImage?
  /// How the device was held, and how far she turned the picture: a half turn is remembered, as in the camera.
  @State private var held: Int?
  @State private var turns = 0
  @State private var unreadable = false
  @State private var picking = false
  @State private var another: PhotosPickerItem?

  private var gallery: Bool {
    if case .chosen = source { return true }
    return false
  }

  /// Under UI tests (-functionPicture) a drawn page stands in for the camera.
  static let sample = ProcessInfo.processInfo.arguments.contains("-functionPicture")

  var body: some View {
    ZStack {
      CameraScreen.night.ignoresSafeArea()
      if !gallery {
        CameraPart(pages: [], onClose: onClose, onTaken: { s in
          held = s.held
          turns = 0
          withAnimation(.easeOut(duration: 0.18)) { picture = s.picture }
        }, onSave: {})
      }
      if gallery || picture != nil {
        CropPart(
          picture: picture, unreadable: unreadable, gallery: gallery,
          onClose: { if gallery { onClose() } else { withAnimation(.easeOut(duration: 0.14)) { picture = nil } } },
          onAgain: { if gallery { picking = true } else { withAnimation(.easeOut(duration: 0.14)) { picture = nil } } },
          onTurned: {
            turns += 1
            picture = $0
          },
          onUse: { text in
            if let held, turns % 4 == 2 { CameraTurns.learn(held) }
            onUse(text)
          }
        )
        .transition(.opacity)
      }
    }
    .environment(\.tali, ColorTheme.current.dark)
    .environment(\.layoutDirection, .leftToRight)
    .preferredColorScheme(.dark)
    .statusBarHidden()
    .photosPicker(isPresented: $picking, selection: $another, matching: .images)
    .onChange(of: another) { _, item in
      guard let item else { return }
      another = nil
      Task { await open(item) }
    }
    .task {
      if case let .chosen(item) = source { await open(item) }
      if Self.sample { picture = PageImaging.sampleFunction() }
    }
  }

  private func open(_ item: PhotosPickerItem) async {
    picture = nil
    unreadable = false
    turns = 0
    let data = try? await item.loadTransferable(type: Data.self)
    let made = await Task.detached(priority: .userInitiated) { data.flatMap { UIImage(data: $0) }?.upright(maxSide: PageImaging.maxSide) }.value
    if let made { picture = made } else { unreadable = true }
  }
}

/// What the picture says so far.
private enum Reading: Equatable {
  case working
  case nothing
  case found(String)
}

private struct CropPart: View {
  var picture: UIImage?
  var unreadable: Bool
  var gallery: Bool
  var onClose: () -> Void
  var onAgain: () -> Void
  var onTurned: (UIImage) -> Void
  var onUse: (String) -> Void
  @Environment(\.tali) private var c
  @State private var frame = Self.start
  @State private var dragging = false
  @State private var touched = false
  @State private var placed = false
  @State private var turning = false
  @State private var reading = Reading.working
  @State private var view: UIImage?

  /// Where the frame starts until the writing's been found: a wide strip across the middle.
  private static let start = CGRect(x: 0.08, y: 0.3, width: 0.84, height: 0.4)

  private struct Key: Equatable {
    var picture: ObjectIdentifier?
    var frame: CGRect
    var ready: Bool
  }

  var body: some View {
    GeometryReader { geo in
      let wide = geo.size.width > geo.size.height
      let short = geo.size.height < Layout.shortHeight
      let edge: CGFloat = short ? 12 : 20
      let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
      ZStack(alignment: .topLeading) {
        layout {
          ZStack {
            if let view {
              CropFrame(picture: view, frame: $frame) { on in
                if on {
                  touched = true
                  reading = .working
                }
                dragging = on
              }
            } else if unreadable {
              Text(L("function_photo_unreadable")).font(TaliType.bodyLarge).foregroundStyle(c.inkMuted).multilineTextAlignment(.center)
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          // Clear of the × in the corner.
          .padding(EdgeInsets(top: wide ? edge : edge + 60, leading: wide ? edge + 60 : edge, bottom: edge, trailing: edge))
          panel(wide: wide, short: short)
            .padding(short ? 8 : 16)
            .frame(width: wide ? (short ? 296 : 352) : nil)
            .frame(maxHeight: wide ? .infinity : nil)
        }
        RoundButton(icon: "xmark", label: L("close"), action: onClose).padding(edge)
      }
    }
    .background(CameraScreen.night.ignoresSafeArea())
    // Round the writing nearest the middle, unless she's already dragging the frame herself.
    .task(id: picture.map(ObjectIdentifier.init)) {
      frame = Self.start
      reading = .working
      touched = false
      placed = false
      view = nil
      guard let picture else { return }
      let (shown, found) = await Task.detached(priority: .userInitiated) { (picture.scaled(maxSide: PageImaging.viewSide), FunctionPictures.find(picture)) }.value
      guard !Task.isCancelled else { return }
      view = shown
      if let found, !touched {
        // A moment, so the frame is seen moving onto the function.
        try? await Task.sleep(for: .milliseconds(60))
        if !touched { withAnimation(Ease.outStrong(duration: 0.3)) { frame = found } }
      }
      placed = true
    }
    // Read again whenever the frame comes to rest.
    .task(id: Key(picture: picture.map(ObjectIdentifier.init), frame: frame, ready: !dragging && (placed || touched))) {
      guard let picture, !dragging, placed || touched else { return }
      try? await Task.sleep(for: .milliseconds(120))
      guard !Task.isCancelled else { return }
      let f = frame
      let text = await Task.detached(priority: .userInitiated) { FunctionPictures.read(picture, f) }.value
      guard !Task.isCancelled else { return }
      withAnimation(.easeOut(duration: 0.16)) { reading = text.map { $0.isEmpty ? .nothing : .found($0) } ?? .nothing }
    }
  }

  /// What to do, what it read, and the buttons.
  private func panel(wide: Bool, short: Bool) -> some View {
    VStack(alignment: .leading, spacing: short ? 8 : 12) {
      Text(L("function_photo_title")).font(short ? TaliType.titleMedium : TaliType.titleLarge).foregroundStyle(c.ink)
      Text(L("function_photo_hint")).font(short ? TaliType.bodySmall : TaliType.bodyMedium).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
      ZStack {
        switch reading {
        case let .found(text): WrittenFunction(text: text, ink: c.ink).transition(.opacity)
        case .working where !unreadable:
          // The dots hop at the end of the word, which in Hebrew and Arabic is its left.
          WorkingText(L("function_photo_reading"), font: TaliType.bodyMedium, color: c.inkMuted)
            .environment(\.layoutDirection, UIApplication.shared.userInterfaceLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight)
            .transition(.opacity)
        default: Text(L("function_photo_none")).font(TaliType.bodySmall).foregroundStyle(c.inkMuted).multilineTextAlignment(.center).minimumScaleFactor(0.8).transition(.opacity)
        }
      }
      .padding(.horizontal, 12).padding(.vertical, 6)
      .frame(maxWidth: .infinity)
      .frame(height: short ? 64 : wide ? 110 : 92)
      .background(RoundedRectangle(cornerRadius: 16).fill(c.sunken))
      HStack(spacing: 8) {
        if gallery {
          SmallTool(icon: "photo.on.rectangle", label: L("function_photo_another"), action: onAgain)
        } else {
          SmallTool(icon: "arrow.counterclockwise", label: L("cam_retake"), action: onAgain)
        }
        SmallTool(icon: "rotate.right", label: L("cam_turn"), action: turn)
      }
      .fixedSize(horizontal: false, vertical: true)
      Button { if case let .found(text) = reading { onUse(text) } } label: {
        Label(L("function_photo_use"), systemImage: "checkmark").frame(maxWidth: .infinity)
      }
      .buttonStyle(PrimaryButtonStyle(fills: true))
      .opacity(isFound ? 1 : 0.4)
      .disabled(!isFound)
      .accessibilityIdentifier("function-photo-use")
      if !short { Text(L("function_photo_fix")).font(TaliType.bodySmall).foregroundStyle(c.inkFaint).multilineTextAlignment(.center).frame(maxWidth: .infinity) }
    }
    .padding(short ? 14 : 20)
    .quietSurface()
  }

  private var isFound: Bool {
    if case .found = reading { return true }
    return false
  }

  private func turn() {
    guard !turning, let picture else { return }
    turning = true
    Task {
      let t = await Task.detached(priority: .userInitiated) { picture.turned(1) }.value
      turning = false
      onTurned(t)
    }
  }
}

/// The picture with a frame to crop it by: its corners and sides resize it, inside it's moved. [frame] is in parts of the picture.
private struct CropFrame: View {
  var picture: UIImage
  @Binding var frame: CGRect
  var onDragging: (Bool) -> Void
  @Environment(\.tali) private var c
  /// The frame when she took hold of it, on screen, and which sides move: -1 left or top, 1 right or bottom, 0 neither.
  @State private var hold: (from: CGRect, x: Int, y: Int)?
  @State private var missed = false

  var body: some View {
    GeometryReader { geo in
      let r = fitted(geo.size, picture.size.width / max(picture.size.height, 1))
      let f = CGRect(x: r.minX + frame.minX * r.width, y: r.minY + frame.minY * r.height, width: frame.width * r.width, height: frame.height * r.height)
      ZStack(alignment: .topLeading) {
        Image(uiImage: picture).resizable().frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
        CropShade(picture: r, hole: f).fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
        CropMarks(frame: f, marks: false).stroke(c.accent, lineWidth: 1.5)
        CropMarks(frame: f, marks: true).stroke(c.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
      }
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { v in
            if missed { return }
            if hold == nil {
              hold = grip(v.startLocation, f)
              if hold == nil {
                missed = true
                return
              }
              onDragging(true)
            }
            if let hold, r.width > 0, r.height > 0 { drag(hold, v.translation, r) }
          }
          .onEnded { _ in
            if hold != nil { onDragging(false) }
            hold = nil
            missed = false
          })
      .accessibilityElement()
      .accessibilityLabel(L("function_photo_hint"))
      .accessibilityIdentifier("function-crop")
    }
  }

  private func grip(_ at: CGPoint, _ f: CGRect) -> (from: CGRect, x: Int, y: Int)? {
    let reach: CGFloat = 36
    guard f.insetBy(dx: -reach, dy: -reach).contains(at) else { return nil }
    // Well inside a small frame moves it, rather than any side.
    if f.insetBy(dx: f.width * 0.3, dy: f.height * 0.3).contains(at) { return (f, 0, 0) }
    // The nearer of two sides, when the frame is narrow.
    func side(_ p: CGFloat, _ a: CGFloat, _ b: CGFloat) -> Int {
      if abs(p - a) < reach, abs(p - a) <= abs(p - b) { return -1 }
      return abs(p - b) < reach ? 1 : 0
    }
    return (f, side(at.x, f.minX, f.maxX), side(at.y, f.minY, f.maxY))
  }

  private func drag(_ hold: (from: CGRect, x: Int, y: Int), _ by: CGSize, _ r: CGRect) {
    let least: CGFloat = 28
    let s = hold.from
    var (l, t, rr, b) = (s.minX, s.minY, s.maxX, s.maxY)
    if hold.x == 0 && hold.y == 0 {
      let dx = min(max(by.width, r.minX - s.minX), r.maxX - s.maxX), dy = min(max(by.height, r.minY - s.minY), r.maxY - s.maxY)
      l += dx
      rr += dx
      t += dy
      b += dy
    } else {
      if hold.x < 0 { l = min(max(l + by.width, r.minX), max(r.minX, rr - least)) }
      if hold.x > 0 { rr = max(min(rr + by.width, r.maxX), min(r.maxX, l + least)) }
      if hold.y < 0 { t = min(max(t + by.height, r.minY), max(r.minY, b - least)) }
      if hold.y > 0 { b = max(min(b + by.height, r.maxY), min(r.maxY, t + least)) }
    }
    frame = CGRect(x: (l - r.minX) / r.width, y: (t - r.minY) / r.height, width: (rr - l) / r.width, height: (b - t) / r.height)
  }
}

/// A frame whose sides glide when it's moved by itself.
private typealias FrameSides = AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>

private func sidesOf(_ r: CGRect) -> FrameSides { FrameSides(AnimatablePair(r.minX, r.minY), AnimatablePair(r.width, r.height)) }
private func frameOf(_ s: FrameSides) -> CGRect { CGRect(x: s.first.first, y: s.first.second, width: s.second.first, height: s.second.second) }

private struct CropShade: Shape {
  var picture: CGRect
  var hole: CGRect
  var animatableData: FrameSides {
    get { sidesOf(hole) }
    set { hole = frameOf(newValue) }
  }

  func path(in _: CGRect) -> Path {
    var p = Path(picture)
    p.addRect(hole)
    return p
  }
}

/// The frame's line, or ([marks]) its corners and the middle of each side.
private struct CropMarks: Shape {
  var frame: CGRect
  var marks: Bool
  var animatableData: FrameSides {
    get { sidesOf(frame) }
    set { frame = frameOf(newValue) }
  }

  func path(in _: CGRect) -> Path {
    let f = frame
    if !marks { return Path(f) }
    var p = Path()
    let arm = min(20, f.width / 3, f.height / 3)
    for (x, dx) in [(f.minX, arm), (f.maxX, -arm)] {
      for (y, dy) in [(f.minY, arm), (f.maxY, -arm)] {
        p.move(to: CGPoint(x: x + dx, y: y))
        p.addLine(to: CGPoint(x: x, y: y))
        p.addLine(to: CGPoint(x: x, y: y + dy))
      }
      p.move(to: CGPoint(x: x, y: f.midY - arm / 2))
      p.addLine(to: CGPoint(x: x, y: f.midY + arm / 2))
    }
    for y in [f.minY, f.maxY] {
      p.move(to: CGPoint(x: f.midX - arm / 2, y: y))
      p.addLine(to: CGPoint(x: f.midX + arm / 2, y: y))
    }
    return p
  }
}
