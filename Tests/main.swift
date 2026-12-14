import CoreGraphics
import Foundation

@MainActor
func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    precondition(condition(), message)
}

let formatter = ISO8601DateFormatter()
@MainActor
func date(_ value: String) -> Date {
    formatter.date(from: value)!
}
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!

let testDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: testDirectory) }
let configDirectory = testDirectory.appendingPathComponent(".forcerest")
let config = configDirectory.appendingPathComponent("config")
try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
let rulesText = """
    # 小时与每日规则的提前量不同
    *:30 8 每小时 休息
    21:30 3 该下班啦
    *:00 5 正点
    00:00 4 跨天
    *:15:06 6 短休
    """
try rulesText.write(to: config, atomically: true, encoding: .utf8)
let rules = RestRules.load(from: config)
let preserved = try Data(contentsOf: config)
expect(preserved == Data(rulesText.utf8), "Preserve valid custom configuration verbatim")
var schedule = RestSchedule(rules: rules)
@MainActor
func check(_ timestamp: String, _ message: String?, _ remaining: Double = 0) {
    let now = date(timestamp + "+08:00")
    let due = schedule.due(at: now, calendar: calendar)
    expect(due?.message == message, "Message at " + timestamp)
    if let due {
        expect(due.end.timeIntervalSince(now) == remaining, "Remaining window at " + timestamp)
    }
}
check("2026-10-22T20:29:51", nil)
check("2026-10-22T20:29:52", "每小时 休息", 8)
check("2026-10-22T21:29:52", nil)
check("2026-10-22T21:29:56", nil)
check("2026-10-22T21:29:57", "该下班啦", 3)
check("2026-10-22T21:29:59", "该下班啦", 1)
check("2026-10-22T21:30:00", nil)
check("2026-10-22T22:29:52", "每小时 休息", 8)
check("2026-10-22T22:59:55", "正点", 5)
check("2026-10-22T23:59:55", nil)
check("2026-10-22T23:59:56", "跨天", 4)
check("2026-10-23T21:29:57", "该下班啦", 3)

let start = date("2026-10-22T10:15:00+08:00")
let rest = schedule.due(at: start, calendar: calendar)!
schedule.begin(rest, at: start.addingTimeInterval(0.25), uptime: 100)
expect(schedule.secondsRemaining(at: 100) == 6, "Round fractional seconds up")
expect(schedule.secondsRemaining(at: 104) == 2, "Missed callbacks use elapsed uptime")
expect(schedule.secondsRemaining(at: 108) == 0, "Expired break")
expect(schedule.due(at: start, calendar: calendar) == nil, "No nested break")
schedule.end()
expect(schedule.secondsRemaining(at: 108) == nil, "Clear countdown")
expect(schedule.due(at: start.addingTimeInterval(1), calendar: calendar) == nil,
       "Do not repeat the same target after sleep")
expect(schedule.due(at: start.addingTimeInterval(3600), calendar: calendar) != nil,
       "Same target next hour triggers")

// Recover the full on-disk configuration and use it in the same launch.
try FileManager.default.removeItem(at: configDirectory)
for contents: Data? in [nil, nil, Data(), Data("*:01 4 valid\ninvalid".utf8), Data([0xff])] {
    // The first pass starts without a directory; the second starts without a file.
    if let contents {
        try contents.write(to: config)
    } else if FileManager.default.fileExists(atPath: config.path) {
        try FileManager.default.removeItem(at: config)
    }
    schedule = RestSchedule(rules: RestRules.load(from: config))
    let restored = try Data(contentsOf: config)
    expect(restored == Data(RestRules.defaultText.utf8), "Restore the complete UTF-8 template")
    for (minute, lead) in [(15, 30), (28, 120), (45, 30), (57, 180)] {
        check("2026-10-22T10:\(minute):00", "～休息眼睛喝水！～", Double(lead))
    }
    check("2026-10-22T12:28:00", nil)
    check("2026-10-22T12:29:00", "～～吃饭吃饭！～～", 60)
    check("2026-10-22T21:29:00", nil)
    check("2026-10-22T21:29:30", "～～下班下班！～～", 30)
}

var releases = 0
var contextRequests = 0
let failedCapture = DisplayCapture(acquire: { .failure }, drawingSurfaces: {
    contextRequests += 1
    return nil
}, releaseDisplays: {
    releases += 1
    return .success
})
expect(!failedCapture.capture(), "Capture failure is reported")
failedCapture.release()
expect(contextRequests == 0 && releases == 0, "Failed acquisition owns no resources")

var acquisitions = 0
let bitmap = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                       bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let secondBitmap = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                             bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func pixelBytes(_ context: CGContext) -> [UInt8] {
    Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: 4))
}
var supplyContext = false
let capture = DisplayCapture(acquire: {
    acquisitions += 1
    return .success
}, drawingSurfaces: {
    supplyContext ? [
        DisplayCapture.Surface(context: bitmap, size: CGSize(width: 1, height: 1)),
        DisplayCapture.Surface(context: secondBitmap, size: CGSize(width: 1, height: 1)),
    ] : nil
}, releaseDisplays: {
    releases += 1
    return .success
})
expect(!capture.capture(), "Missing context is reported as failure")
expect(capture.context == nil && releases == 1, "Missing context immediately releases displays")
capture.release()
expect(releases == 1, "Rollback does not cause duplicate release")
var retrySchedule = RestSchedule(rules: rules)
expect(retrySchedule.due(at: start, calendar: calendar)?.message == "短休",
       "Uncommitted capture attempt can retry")
supplyContext = true
expect(capture.capture(), "A failed attempt can recover")
retrySchedule.begin(rest, at: start, uptime: 100)
expect(capture.isBlackoutEnabled, "Every new break starts black")
capture.drawBackgrounds()
for context in [bitmap, secondBitmap] {
    expect(pixelBytes(context).sorted() == [0, 0, 0, 255], "All screens are opaque black")
}
capture.revealContents()
capture.drawBackgrounds()
for context in [bitmap, secondBitmap] {
    expect(pixelBytes(context) == [0, 0, 0, 0], "Esc clears every screen to transparent")
}
expect(capture.context != nil && releases == 1, "Esc preserves exclusive capture")
expect(retrySchedule.secondsRemaining(at: 104) == 2, "Esc preserves the countdown deadline")
expect(capture.capture() && acquisitions == 2, "Active capture is not acquired twice")
expect(!capture.isBlackoutEnabled, "Repeated capture and redraw do not re-enable black in the same break")
capture.drawBackgrounds()
expect(pixelBytes(bitmap) == [0, 0, 0, 0], "Subsequent frames stay transparent")
capture.release()
capture.release()
expect(capture.context == nil && releases == 2, "Release succeeds once and clears context")
expect(capture.capture() && capture.isBlackoutEnabled, "The next break restores black")
capture.drawBackgrounds()
expect(pixelBytes(bitmap).sorted() == [0, 0, 0, 255], "Next break paints opaque black again")
capture.release()
print("All scheduling, display capture, and blackout regression checks passed.")
