// Turns the MacBook's own screen black while the lid is closed.
//
// The display has to stay "on" for remote apps such as Parsec to have a
// picture to send, so only its backlight is switched off (brightness 0).
// macOS has no public call for this, so it uses DisplayServices, the system
// framework behind the brightness keys. If that is ever missing, nothing
// happens and the rest of the app works as before.

import CoreGraphics
import Foundation

final class BuiltInScreen {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private let getBrightness: GetBrightness?
    private let setBrightness: SetBrightness?

    // The brightness to go back to. Kept on disk too, so that it can still
    // be restored if the app is killed while the screen is black.
    private let savedKey = "brightnessBeforeLidClosed"
    private var saved: Float? {
        get { UserDefaults.standard.object(forKey: savedKey) as? Float }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: savedKey) }
            else { UserDefaults.standard.removeObject(forKey: savedKey) }
        }
    }

    init() {
        let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        getBrightness = dlsym(lib, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetBrightness.self) }
        setBrightness = dlsym(lib, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetBrightness.self) }
    }

    /// Safe to call repeatedly: it only acts when something has to change.
    func setBlack(_ black: Bool) {
        // No built-in screen online, for example lid closed with an external
        // monitor: macOS has already switched it off. Try again next time.
        guard let getBrightness, let setBrightness, let id = builtInDisplay() else { return }
        if black {
            var now: Float = 0
            guard getBrightness(id, &now) == 0, now > 0 else { return }
            if saved == nil { saved = now }
            _ = setBrightness(id, 0)
        } else if let level = saved, setBrightness(id, level) == 0 {
            saved = nil
        }
    }

    private func builtInDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }
}
