import ComposableArchitecture
import SwiftUI
import Testing
import UIKit

@testable import StudyFeature

/// Between the last rating and "All caught up" the content is empty; the theme must still fill the screen.
@MainActor
struct StudyViewTests {
  @Test func theBackgroundFillsTheScreenWhileTheContentIsEmpty() {
    var state = StudyFeature.State()
    state.phase = .studying
    let pixels = render(StudyView(store: Store(initialState: state) {}), width: 390, height: 844)

    for (x, y) in [(2, 2), (387, 2), (2, 841), (387, 841), (195, 841)] {
      #expect(pixels[(y * 390 + x) * 4 + 3] == 255, "transparent at (\(x), \(y))")
    }
  }

  /// RGBA bytes, top row first. Drawn by Core Graphics into our own bitmap: `ImageRenderer.cgImage` rasterizes on the
  /// GPU, and on CI's virtual GPU it sometimes left the region at the origin unwritten (alpha 0 at (2, 2) only).
  private func render(_ view: some View, width: Int, height: Int) -> [UInt8] {
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let renderer = ImageRenderer(content: view.frame(width: CGFloat(width), height: CGFloat(height)))
    pixels.withUnsafeMutableBytes { buffer in
      let context = CGContext(
        data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )!
      renderer.render { _, draw in draw(context) }
    }
    return pixels
  }
}
