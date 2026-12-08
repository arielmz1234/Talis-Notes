import ImageIO
import TaliCore
import UIKit

/// A picture on the page with its image, as the page layer draws it.
struct PlacedPicture: @unchecked Sendable {
  var row: PictureRow
  var image: CGImage
  var rect: CGRect { CGRect(row.rect) }
}

/// A picture item (kind 2) with its image, read from the app's images folder at a size that suits
/// the page (a PDF page or photo is never decoded at full size).
func picture(from row: ItemRow) -> PlacedPicture? {
  guard let p = PictureRow(row) else { return nil }
  return placed(p)
}

func placed(_ p: PictureRow) -> PlacedPicture? {
  pictureImage(p, pixelsPerUnit: 2, cap: 2400).map { PlacedPicture(row: p, image: $0) }
}

/// The part of [p]'s picture that shows (its crop), decoded at about [pixelsPerUnit] pixels per world
/// unit on the page and at most [cap] on the whole picture's long side; nil keeps every pixel.
func pictureImage(_ p: PictureRow, pixelsPerUnit: CGFloat?, cap: CGFloat? = nil) -> CGImage? {
  guard !p.file.contains("/"), p.rect.width > 0, p.rect.height > 0 else { return nil }
  let url = AppFiles.folders.images.appendingPathComponent(p.file)
  guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
  var opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true]
  if let pixelsPerUnit {
    let whole = p.whole
    let side = CGFloat(max(whole.width, whole.height)) * pixelsPerUnit
    opts[kCGImageSourceThumbnailMaxPixelSize] = max(min(side, cap ?? side), 1)
  }
  guard var image = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
  if let c = p.crop {
    let w = CGFloat(image.width), h = CGFloat(image.height)
    let part = CGRect(x: CGFloat(c.left) * w, y: CGFloat(c.top) * h, width: CGFloat(c.width) * w, height: CGFloat(c.height) * h).integral
    image = image.cropping(to: part) ?? image
  }
  return p.flipX || p.flipY ? flipped(image, x: p.flipX, y: p.flipY) ?? image : image
}

/// [image] mirrored left to right ([x]) and/or upside down ([y]): a picture mirrored with Mirror.
/// Done once here, so the page, the eraser's patches and the export all show it the same way.
private func flipped(_ image: CGImage, x: Bool, y: Bool) -> CGImage? {
  let w = image.width, h = image.height
  let space = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
  guard let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space.model == .rgb ? space : CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
  cg.translateBy(x: x ? CGFloat(w) : 0, y: y ? CGFloat(h) : 0)
  cg.scaleBy(x: x ? -1 : 1, y: y ? -1 : 1)
  cg.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
  return cg.makeImage()
}
