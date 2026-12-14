import Foundation

enum IntentType: String, Codable {
    case appointment = "APPOINTMENT_SCHEDULE"
    case account = "BANK_TRANSFER"
    case place = "PLACE"
    case todo = "TODO"

    var label: String {
        switch self {
        case .appointment: return "약속"
        case .account: return "계좌"
        case .place: return "장소"
        case .todo: return "할 일"
        }
    }
}

struct AnalysisResult: Codable {
    var intent: IntentType
    var title: String
    var date: Date?
    var location: String?
    var account: String?
    var bankName: String? = nil
    var amount: String? = nil
    var maskedText: String
    var confidenceScore: Double = 0.95
    var piiMasked: Bool = false
}

protocol IntentAnalyzer {
    func analyze(_ text: String, now: Date) -> AnalysisResult
}
