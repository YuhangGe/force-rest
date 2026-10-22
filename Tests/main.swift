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

var schedule = RestSchedule()
for (minute, duration) in [(15, 30), (28, 120), (45, 30), (57, 180)] {
    let now = date("2026-10-22T10:\(minute):01+08:00")
    expect(schedule.durationDue(at: now, calendar: calendar) == duration, "Scheduled duration")
}
expect(schedule.durationDue(at: date("2026-10-22T10:16:00+08:00"), calendar: calendar) == nil,
       "No break outside scheduled minutes")

let start = date("2026-10-22T10:15:01+08:00")
schedule.begin(at: start, uptime: 100, duration: 30, calendar: calendar)
expect(schedule.secondsRemaining(at: 100) == 30, "Initial countdown")
expect(schedule.secondsRemaining(at: 100.2) == 30, "Round fractional seconds up")
expect(schedule.secondsRemaining(at: 110) == 20, "Use elapsed time across missed callbacks")
expect(schedule.secondsRemaining(at: 160) == 0, "Delayed callback observes expired break")
expect(schedule.durationDue(at: start, calendar: calendar) == nil, "No nested break")
schedule.end()
expect(schedule.secondsRemaining(at: 160) == nil, "Ending a break clears deadline")
expect(schedule.durationDue(at: start.addingTimeInterval(35), calendar: calendar) == nil,
       "Do not repeat a short break in the same minute")
expect(schedule.durationDue(at: start.addingTimeInterval(3600), calendar: calendar) == 30,
       "Same minute next hour after sleep still triggers")
expect(schedule.durationDue(at: start.addingTimeInterval(86400), calendar: calendar) == 30,
       "Same minute next day still triggers")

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
var retrySchedule = RestSchedule()
expect(retrySchedule.durationDue(at: start, calendar: calendar) == 30,
       "Uncommitted capture attempt can retry")
supplyContext = true
expect(capture.capture(), "A failed attempt can recover")
retrySchedule.begin(at: start, uptime: 100, duration: 30, calendar: calendar)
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
expect(retrySchedule.secondsRemaining(at: 110) == 20, "Esc preserves the countdown deadline")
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
