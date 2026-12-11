import Foundation
import WatchConnectivity

/// iPhone side of the Watch link.
final class PhoneSync: NSObject, WCSessionDelegate {
    static let shared = PhoneSync()

    var onEvent: ((WatchEvent) -> Void)?
    var onActivate: (() -> Void)?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func push(_ state: WatchState) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isPaired, s.isWatchAppInstalled,
              let data = try? JSONEncoder().encode(state) else { return }
        try? s.updateApplicationContext([SyncKey.state: data])
    }

    private func handle(_ payload: [String: Any]) {
        guard let data = payload[SyncKey.event] as? Data,
              let ev = try? JSONDecoder().decode(WatchEvent.self, from: data) else { return }
        onEvent?(ev)
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        onActivate?()
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        onActivate?()
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }
}
