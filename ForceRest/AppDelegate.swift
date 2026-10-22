//
//  AppDelegate.swift
//  ForceRest
//
//  Created by me.xiaoge on 2016/12/28, updated to swift on 2026/06/17.
//  Copyright © 2026 me.xiaoge. All rights reserved.
//

import Cocoa
import CoreGraphics

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    // Temporary on-device verification. Set to nil to restore scheduled breaks.
    private let launchTestDuration: Int? = nil

    private var schedule = RestSchedule()
    private var timer: Timer?
    private var keyMonitor: Any?
    private let display = DisplayCapture()
    private var screenSize: CGSize = .zero

    // MARK: - NSApplicationDelegate

    func applicationDidFinishLaunching(_ notification: Notification) {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self,
                       selector: #selector(receiveSleep),
                       name: NSWorkspace.willSleepNotification,
                       object: nil)
        nc.addObserver(self,
                       selector: #selector(receiveWake),
                       name: NSWorkspace.didWakeNotification,
                       object: nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            let isEscape = event.type == .keyDown && event.keyCode == 53
            // AppKit calls local event monitors on the main thread.
            let consumed = MainActor.assumeIsolated {
                guard let self,
                      let remaining = self.schedule.secondsRemaining(at: ProcessInfo.processInfo.systemUptime)
                else { return false }
                if isEscape {
                    self.display.revealContents()
                    self.updateRest(remaining)
                }
                // Consume Esc as well as other keys throughout the break.
                return true
            }
            return consumed ? nil : event
        }
        if let duration = launchTestDuration, !beginRest(duration: duration) {
            NSApp.terminate(nil)
            return
        }
        startTimer()
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        gotoWork()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    // MARK: - Sleep / Wake

    @objc private func receiveSleep() {
        gotoWork()
        timer?.invalidate()
        timer = nil
    }

    @objc private func receiveWake() {
        gotoWork()
        startTimer()
    }

    // MARK: - Timer

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            // This timer is only installed on the main run loop.
            MainActor.assumeIsolated {
                self?.handleTimer()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func handleTimer() {
        let uptime = ProcessInfo.processInfo.systemUptime
        if let remaining = schedule.secondsRemaining(at: uptime) {
            if remaining == 0 {
                gotoWork()
                if launchTestDuration != nil {
                    NSApp.terminate(nil)
                }
            } else {
                updateRest(remaining)
            }
            return
        }

        // Do not fall through to the regular schedule if sleep interrupted the test.
        guard launchTestDuration == nil else {
            NSApp.terminate(nil)
            return
        }
        guard let duration = schedule.durationDue(at: Date()) else { return }
        _ = beginRest(duration: duration)
    }

    private func beginRest(duration: Int) -> Bool {
        guard display.capture() else { return false }
        screenSize = display.screenSize
        schedule.begin(at: Date(), uptime: ProcessInfo.processInfo.systemUptime, duration: duration)
        updateRest(duration)
        return true
    }

    // MARK: - Rest / Work

    private func gotoWork() {
        schedule.end()
        display.release()
        screenSize = .zero
    }

    // MARK: - Display Update

    private func updateRest(_ seconds: Int) {
        guard let ctx = display.context else { return }
        let minutes = seconds / 60
        let secs = seconds % 60
        let countdownText = String(format: "%02d:%02d", minutes, secs)
        let hintText = "～该休息下眼睛啦～"

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        ctx.setAllowsFontSubpixelPositioning(true)
        ctx.setShouldSubpixelPositionFonts(true)

        ctx.setAllowsFontSubpixelQuantization(true)
        ctx.setShouldSubpixelQuantizeFonts(true)
        // Paint every captured display before drawing the main countdown.
        display.drawBackgrounds()

        // Text uses the context fill color.
        ctx.setFillColor(red: 0xD3/255.0, green: 0x20/255.0, blue: 0x29/255.0, alpha: 0.8)


        // System fonts
        guard let hintFont = CTFontCreateUIFontForLanguage(.system, 26, nil),
              let countdownFont = CTFontCreateUIFontForLanguage(.system, 76, nil)
        else { return }

        // Build attributed strings
        let hintAttrs: [CFString: Any] = [
            kCTFontAttributeName: hintFont,
            kCTForegroundColorFromContextAttributeName: true,
        ]
        let countdownAttrs: [CFString: Any] = [
            kCTFontAttributeName: countdownFont,
            kCTForegroundColorFromContextAttributeName: true,
        ]
        guard let hintAttrStr = CFAttributedStringCreate(nil, hintText as CFString, hintAttrs as CFDictionary)
        else { return }

        let hintLine = CTLineCreateWithAttributedString(hintAttrStr)

        // Measure hint typographic bounds
        var hintAscent: CGFloat = 0, hintDescent: CGFloat = 0, hintLeading: CGFloat = 0
        let hintWidth = CTLineGetTypographicBounds(hintLine, &hintAscent, &hintDescent, &hintLeading)

        // Countdown format is always "MM:SS" — exactly 5 characters.
        let charCount = 5
        var charLines: [CTLine] = []
        charLines.reserveCapacity(charCount)
        var charWidths = [CGFloat](repeating: 0, count: charCount)
        var charAscents = [CGFloat](repeating: 0, count: charCount)
        var charDescents = [CGFloat](repeating: 0, count: charCount)

        for (i, ch) in countdownText.enumerated() {
            guard let attrStr = CFAttributedStringCreate(nil, String(ch) as CFString, countdownAttrs as CFDictionary)
            else { return }
            let line = CTLineCreateWithAttributedString(attrStr)
            charLines.append(line)
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            charWidths[i] = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            charAscents[i] = ascent
            charDescents[i] = descent
        }

        // ── Layout ──────────────────────────────────────────────
        // Anchors are px from bottom-right corner; tweak freely.
        let anchorX = screenSize.width - 200
        let anchorY: CGFloat = 136
        let digitSlotWidth: CGFloat = 48   // spacing between adjacent digits
        let colonGap: CGFloat = 40         // spacing between colon and adjacent digit

        // Hint: centered above the countdown.
        let hintVisualCenterY: CGFloat = 200
        let hintBaselineY = hintVisualCenterY - (hintAscent - hintDescent) / 2
        ctx.textPosition = CGPoint(
            x: (anchorX - hintWidth / 2).rounded(),
            y: hintBaselineY.rounded()
        )
        CTLineDraw(hintLine, ctx)

        // Countdown: colon at anchor, digits left/right with separate gaps
        for (i, line) in charLines.enumerated() {
            let slotCenterX: CGFloat
            if i == 2 {
                slotCenterX = anchorX
            } else if i < 2 {
                slotCenterX = anchorX - colonGap - CGFloat(1 - i) * digitSlotWidth
            } else {
                slotCenterX = anchorX + colonGap + CGFloat(i - 3) * digitSlotWidth
            }
            let charX = slotCenterX - charWidths[i] / 2
            // Center each character vertically on anchorY; nudge colon up
            let colonNudge: CGFloat = i == 2 ? 7 : 0
            let visualCenterOffset = (charAscents[i] - charDescents[i]) / 2
            let charY = anchorY - visualCenterOffset + colonNudge
            ctx.textPosition = CGPoint(x: charX.rounded(), y: charY.rounded())
            CTLineDraw(line, ctx)
        }

        ctx.flush()
    }
}
