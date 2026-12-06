import APIClient
import CoreGraphics
import Foundation
import SwiftUI
import Testing
import WidgetKit

@testable import DeckWidget

/// Once studied, today's mark is a plain run mark in every rendering mode: no accent centre dot, no hole in StandBy.
@MainActor
struct StreakGridViewTests {
  let grid: StreakGrid = {
    let start = DeckStats.calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    let stats = DeckStats(total: 1, due: 0, new: 0, reviewedToday: 1, nextDue: nil, history: "sss",
                          historyStart: start, streakStart: start)
    return StreakGrid(stats: stats, calendar: DeckStats.calendar)
  }()

  /// One sampled pixel, premultiplied RGBA.
  struct Pixel {
    let red, green, blue, alpha: UInt8

    func colorDistance(to other: Pixel) -> Int {
      abs(Int(red) - Int(other.red)) + abs(Int(green) - Int(other.green)) + abs(Int(blue) - Int(other.blue))
    }
  }

  /// Today is the last mark (row 3, column 6); returns the pixel at its centre and 3 pt right of it (still inside the mark).
  /// Drawn by Core Graphics into our own bitmap, not `ImageRenderer.cgImage`: that rasterizes on the GPU, and CI's
  /// virtual GPU sometimes leaves regions unwritten (alpha 0), as in `StudyViewTests`.
  func todayPixels(_ mode: WidgetRenderingMode) throws -> (centre: Pixel, edge: Pixel) {
    #expect(grid.marks.last?.status == .todayStudied)
    let (width, height) = (7 * Int(StreakGridView.pitch), 4 * Int(StreakGridView.pitch))
    let renderer = ImageRenderer(content: StreakGridView(grid: grid).environment(\.widgetRenderingMode, mode))
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    try pixels.withUnsafeMutableBytes { buffer in
      let context = try #require(CGContext(
        data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ))
      renderer.render { _, draw in draw(context) }
    }
    let (x, y) = (Int(6.5 * StreakGridView.pitch), Int(3.5 * StreakGridView.pitch))
    func pixel(_ x: Int, _ y: Int) -> Pixel {
      let i = (y * width + x) * 4
      return Pixel(red: pixels[i], green: pixels[i + 1], blue: pixels[i + 2], alpha: pixels[i + 3])
    }
    return (pixel(x, y), pixel(x + 3, y))
  }

  func expectPlainRunMark(_ mode: WidgetRenderingMode) throws {
    let pixels = try todayPixels(mode)
    #expect(pixels.centre.alpha > 200, "\(pixels)")
    #expect(pixels.edge.alpha > 200, "\(pixels)")
    #expect(pixels.centre.colorDistance(to: pixels.edge) < 30, "\(pixels)")
  }

  @Test func fullColorHasNoAccentDot() throws { try expectPlainRunMark(.fullColor) }

  @Test func vibrantHasNoHole() throws { try expectPlainRunMark(.vibrant) }
}
