import PencilKit
import TaliCore
import UIKit

/// Plain paper under the page's tiles: where none is drawn yet (scrolled very fast to a part of the
/// notebook not drawn ahead), blank paper shows rather than the desk. An endless canvas needs none.
final class PaperUnderlay: UIView {
  private var rects: [CGRect] = []
  private var colour: UIColor?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    backgroundColor = .clear
    isUserInteractionEnabled = false
  }

  required init?(coder: NSCoder) { fatalError() }

  /// The pages (world units) and the paper's own colour.
  func show(_ pages: [CGRect], _ paper: UIColor) {
    if pages == rects, colour.map({ $0.isEqual(paper) }) ?? false { return }
    rects = pages
    colour = paper
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    var sheets = layer.sublayers ?? []
    while sheets.count > pages.count { sheets.removeLast().removeFromSuperlayer() }
    while sheets.count < pages.count {
      let sheet = CALayer()
      layer.addSublayer(sheet)
      sheets.append(sheet)
    }
    for (sheet, page) in zip(sheets, pages) {
      sheet.frame = page
      sheet.backgroundColor = paper.cgColor
    }
    CATransaction.commit()
  }
}

extension NoteCanvas.Coordinator {
  /// The overlay layer that carries picked-up writing.
  static let carriedInk = "carried-ink"

  /// Keeps the plain paper under the pages in step with them.
  func layoutUnderlay() {
    guard let canvas, let underlay, let pages else { return }
    let z = canvas.zoomScale
    underlay.layer.anchorPoint = .zero
    underlay.bounds = CGRect(origin: .zero, size: pages.worldSize)
    underlay.transform = CGAffineTransform(scaleX: z, y: z)
    underlay.layer.position = .zero
    underlay.show(paged ? layout.all(pageCount).map { CGRect($0) } : [], parent.settings.paper.paperColor)
  }
}
