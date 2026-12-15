// The updater waits for the work a relay restart would interrupt. — GPT-6.1 Sol
import Foundation
struct RelayUpdateSnapshot {
    var known: Bool
    var appPresent: Bool
    var running: Bool
    var busy: Bool
    var ownsMute: Bool
    var ioActive: Bool
    var restorationPending: Bool
    var ready: Bool { known && !running && !busy && !ownsMute && !ioActive && !restorationPending }
    var waitingReason: String {
        if !known { return "Waiting for verified relay status" }
        if running || ioActive { return "Waiting for relay playback to finish" }
        if busy || restorationPending || ownsMute { return "Waiting for the relay to finish its audio change" }
        return "Ready to install"
    }
}
