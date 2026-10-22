import CoreGraphics
import Foundation

@MainActor
final class DisplayCapture {
    struct Surface {
        let context: CGContext
        let size: CGSize
    }

    private var surfaces: [Surface] = []
    var context: CGContext? { surfaces.first?.context }
    var screenSize: CGSize { surfaces.first?.size ?? .zero }
    private(set) var isBlackoutEnabled = false
    private let acquire: () -> CGError
    private let drawingSurfaces: @MainActor () -> [Surface]?
    private let releaseDisplays: () -> CGError

    init(acquire: @escaping () -> CGError = { CGCaptureAllDisplays() },
         drawingSurfaces: @escaping @MainActor () -> [Surface]? = DisplayCapture.systemSurfaces,
         releaseDisplays: @escaping () -> CGError = { CGReleaseAllDisplays() }) {
        self.acquire = acquire
        self.drawingSurfaces = drawingSurfaces
        self.releaseDisplays = releaseDisplays
    }

    private static func systemSurfaces() -> [Surface]? {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return nil }
        // Keep the main display first, where AppDelegate draws the countdown.
        let main = CGMainDisplayID()
        let ordered = [main] + displays.prefix(Int(count)).filter { $0 != main }
        var result: [Surface] = []
        for display in ordered {
            guard let context = CGDisplayGetDrawingContext(display) else { return nil }
            result.append(Surface(context: context, size: CGDisplayBounds(display).size))
        }
        return result
    }

    func capture() -> Bool {
        guard surfaces.isEmpty else { return true }
        let error = acquire()
        guard error == .success else {
            NSLog("Failed to capture displays: %d", error.rawValue)
            return false
        }
        guard let surfaces = drawingSurfaces(), !surfaces.isEmpty else {
            _ = releaseDisplays()
            NSLog("Failed to obtain drawing contexts; released captured displays")
            return false
        }
        self.surfaces = surfaces
        isBlackoutEnabled = true
        return true
    }

    /// Esc changes only the background; exclusive display capture stays active.
    func revealContents() {
        isBlackoutEnabled = false
    }

    func drawBackgrounds() {
        for surface in surfaces {
            let bounds = CGRect(origin: .zero, size: surface.size)
            let context = surface.context
            context.saveGState()
            context.clear(bounds)
            if isBlackoutEnabled {
                context.setFillColor(CGColor(gray: 0, alpha: 1))
                context.fill(bounds)
            }
            context.restoreGState()
            context.flush()
        }
    }

    func release() {
        guard !surfaces.isEmpty else { return }
        surfaces = []
        isBlackoutEnabled = false
        _ = releaseDisplays()
    }
}
