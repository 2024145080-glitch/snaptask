import Foundation
import NaturalLanguage
import CoreML

enum PredictedIntent: String {
    case appointmentSchedule = "APPOINTMENT_SCHEDULE"
    case bankTransfer = "BANK_TRANSFER"
    case place = "PLACE"
    case todo = "TODO"
}

final class IntentMLService {
    static let shared = IntentMLService()
    private let nlModel: NLModel?

    private init() {
        if let coreMLModel = try? IntentClassifier(configuration: MLModelConfiguration()).model {
            self.nlModel = try? NLModel(mlModel: coreMLModel)
        } else {
            self.nlModel = nil
        }
    }

    /// OCR 추출 텍스트를 분석하여 의도(라벨)와 신뢰도(0.0 ~ 1.0) 반환
    func predict(text: String) -> (intent: PredictedIntent, confidence: Double) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let nlModel = nlModel,
              let label = nlModel.predictedLabel(for: cleaned),
              let intent = PredictedIntent(rawValue: label) else {
            return (.todo, 0.0)
        }

        let hypotheses = nlModel.predictedLabelHypotheses(for: cleaned, maximumCount: 1)
        let confidence = hypotheses[label] ?? 0.0
        return (intent, confidence)
    }
}
