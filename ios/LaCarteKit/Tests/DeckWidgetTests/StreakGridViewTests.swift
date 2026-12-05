import APIClient
import CoreGraphics
import Foundation
import SwiftUI
import Testing
import WidgetKit

@testable import DeckWidget

/// The studied-today mark keeps its centre dot readable in every rendering mode: an accent dot in full colour, a hole
/// in vibrant (StandBy), where every shape is drawn in one ink.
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

  /// Today is the last mark (row 3, column 6); returns the pixel at its centre and 3 pt right of it (inside the ring).
  func todayPixels(_ mode: WidgetRenderingMode) throws -> (centre: Pixel, ring: Pixel) {
    #expect(grid.marks.last?.status == .todayStudied)
    let renderer = ImageRenderer(content: StreakGridView(grid: grid).environment(\.widgetRenderingMode, mode))
    renderer.scale = 1
    let image = try #require(renderer.cgImage)
    let (width, height) = (image.width, image.height)
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let context = try #require(CGContext(
      data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let (x, y) = (Int(6.5 * StreakGridView.pitch), Int(3.5 * StreakGridView.pitch))
    func pixel(_ x: Int, _ y: Int) -> Pixel {
      let i = (y * width + x) * 4
      return Pixel(red: pixels[i], green: pixels[i + 1], blue: pixels[i + 2], alpha: pixels[i + 3])
    }
    return (pixel(x, y), pixel(x + 3, y))
  }

  @Test func vibrantPunchesTheDotOut() throws {
    let pixels = try todayPixels(.vibrant)
    #expect(pixels.centre.alpha < 40)
    #expect(pixels.ring.alpha > 200)
  }

  @Test func fullColorFillsTheDotWithTheAccent() throws {
    let pixels = try todayPixels(.fullColor)
    #expect(pixels.centre.alpha > 200)
    #expect(pixels.ring.alpha > 200)
    #expect(pixels.centre.colorDistance(to: pixels.ring) > 120)
  }
}
