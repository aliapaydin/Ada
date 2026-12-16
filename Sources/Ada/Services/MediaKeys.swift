import AppKit
import ApplicationServices

/// Klavyedeki ⏯ ⏭ ⏮ tuşlarını taklit eder. macOS bu tuşları "şu an çalan" uygulamaya
/// (tarayıcı sekmesi dahil) yönlendirir; kontrol edilemeyen kaynaklar için yedek yol.
/// Erişilebilirlik izni gerekir.
@MainActor
enum MediaKeys {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func send(_ command: MediaController.Command) {
        // NX_KEYTYPE_PLAY = 16, NX_KEYTYPE_NEXT = 17, NX_KEYTYPE_PREVIOUS = 18
        let key: Int32
        switch command {
        case .toggle: key = 16
        case .next: key = 17
        case .prev: key = 18
        }
        post(key, down: true)
        post(key, down: false)
    }

    private static func post(_ key: Int32, down: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
        let state: Int32 = down ? 0xa : 0xb
        let data1 = Int((key << 16) | (state << 8))
        guard let event = NSEvent.otherEvent(with: .systemDefined,
                                             location: .zero,
                                             modifierFlags: flags,
                                             timestamp: 0,
                                             windowNumber: 0,
                                             context: nil,
                                             subtype: 8,
                                             data1: data1,
                                             data2: -1) else { return }
        event.cgEvent?.post(tap: .cghidEventTap)
    }
}
