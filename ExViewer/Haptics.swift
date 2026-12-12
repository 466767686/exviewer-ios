import UIKit

/// 对应 Android 的 Vibrator（Bridge.vibrate）。
/// RN 里 HapticFeedback.impactOccurred(s) / notificationOccurred(t) 都走这里。
enum Haptics {
    static func fire(_ kind: String) {
        switch kind {
        case "success":
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case "warning":
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case "error":
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case "medium":
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case "heavy":
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        case "rigid":
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        case "soft":
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        default:
            // Android：light / selectionChanged 都是最短的一下
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}
