/// The HID link, helper connection and usable audio path become ready independently.
struct SiriVoiceStatus {
    let status: String
    let outputReady: Bool
    let streaming: Bool

    var isPreparing: Bool {
        status.hasPrefix("preparing") || ["starting", "ipc_ready", "authorizing", "awaiting_stream"].contains(status)
    }

    var cardKey: String? {
        switch detailKey {
        case "local.siri.authorizing": return "local.siri.card.authorizing"
        case "local.siri.confirming": return "local.siri.card.confirming"
        case "local.siri.confirmation_timeout": return "local.siri.card.timeout"
        case "local.siri.rejected": return "local.siri.card.rejected"
        case "local.siri.not_retained": return "local.siri.card.not_retained"
        case "local.siri.cancelled": return "local.siri.card.cancelled"
        case "local.siri.starting": return "local.siri.card.starting"
        case "local.siri.local_timeout", "local.siri.profile": return "local.siri.card.stream"
        case "local.siri.service.available", "local.siri.service.error", "local.siri.service.restore",
             "local.siri.service.missing", "local.siri.service.outdated", "local.siri.service.pending": return "local.siri.card.service"
        default: return status.contains("authorization_") ? "local.siri.card.authorization" : nil
        }
    }

    var detailKey: String {
        switch status {
        case "ready":
            if streaming { return "connection.status.voice_streaming" }
            return outputReady ? "local.siri.ready" : "local.siri.output_pending"
        case "waiting_for_remote": return "local.siri.waiting"
        case "disabled": return "local.siri.disabled"
        case "authorizing": return "local.siri.authorizing"
        case "awaiting_stream": return "local.siri.confirming"
        case "unavailable:hci_voice_tracing_disabled": return "local.siri.profile"
        case "unavailable:authorization_service_pending": return "local.siri.service.pending"
        case "unavailable:hci_service_missing": return "local.siri.service.missing"
        case "unavailable:hci_service_not_installed": return "local.siri.service.available"
        case "unavailable:hci_service_outdated": return "local.siri.service.outdated"
        case "unavailable:hci_local_stream_timeout": return "local.siri.local_timeout"
        case "unavailable:hci_restore_failed": return "local.siri.service.restore"
        case let value where value.hasPrefix("unavailable:hci_"): return "local.siri.service.error"
        case "unavailable:packet_stream_authorization_timed_out": return "local.siri.timeout"
        case "unavailable:packet_stream_authorization_confirmation_timed_out": return "local.siri.confirmation_timeout"
        case "unavailable:packet_stream_authorization_rejected": return "local.siri.rejected"
        case let value where value.hasPrefix("unavailable:packet_stream_authorization_not_retained_"):
            return "local.siri.not_retained"
        case "unavailable:packet_stream_authorization_cancelled": return "local.siri.cancelled"
        case "unavailable:multiple_remotes": return "local.siri.multiple"
        case "unavailable:opus_decoder_missing", "unavailable:helper_missing",
             "unavailable:helper_start_failed": return "local.siri.missing"
        case let value where value.contains("authorization_rule_"): return "local.siri.conflict"
        case let value where value.contains("authorization_"): return "local.siri.authorize"
        default: return isPreparing ? "local.siri.starting" : "local.siri.failed"
        }
    }
}
