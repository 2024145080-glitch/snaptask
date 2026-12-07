import Foundation
import CoreML
import NaturalLanguage

struct HybridAIAnalyzer: IntentAnalyzer {
    private let ruleAnalyzer = RuleBasedAnalyzer()
    private let mlModel: NLModel?

    init() {
        // Create ML로 만든 IntentClassifier 모델을 NaturalLanguage 모델로 래핑
        if let coreMLModel = try? IntentClassifier(configuration: MLModelConfiguration()).model {
            self.mlModel = try? NLModel(mlModel: coreMLModel)
        } else {
            self.mlModel = nil
        }
    }

    func analyze(_ text: String, now: Date = Date()) -> AnalysisResult {
        // 1. 기존 정규식 기반 추출 (날짜, 계좌번호, 기본 장소, PII 마스킹)
        var result = ruleAnalyzer.analyze(text, now: now)

        // 2. 정규식으로 장소를 못 찾았다면 Apple 내장 NLTagger(NER)로 지명/기관명 추출 보완
        if result.location == nil {
            result.location = extractPlaceWithNLTagger(from: text)
        }

        // 3. Create ML 온디바이스 모델로 문맥 기반 의도(Intent) 및 신뢰도 추론
        if let mlModel {
            let hypotheses = mlModel.predictedLabelHypotheses(for: text, maximumCount: 1)
            if let (predictedRaw, confidence) = hypotheses.first,
               let aiIntent = IntentType(rawValue: predictedRaw) {

                // 계좌번호나 명확한 날짜가 정규식으로 잡힌 경우엔 규칙 우선, 그 외 문맥은 AI 판단 적용
                if result.account == nil && result.date == nil {
                    result.intent = aiIntent
                    result.confidenceScore = confidence
                    result.title = makeTitle(for: aiIntent, location: result.location, maskedText: result.maskedText)
                } else {
                    result.confidenceScore = max(confidence, 0.90)
                }
            }
        }

        return result
    }

    /// Apple NaturalLanguage 프레임워크로 문장 속 장소/지명(PlaceName/OrganizationName) 추출
    private func extractPlaceWithNLTagger(from text: String) -> String? {
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var foundPlace: String?

        let options: NLTagger.Options = [.omitPunctuation, .omitWhitespace, .joinNames]
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: options) { tag, range in
            if tag == .placeName || tag == .organizationName {
                let candidate = String(text[range])
                // 은행명은 장소에서 제외
                if !candidate.contains("은행") && !candidate.contains("뱅크") {
                    foundPlace = candidate
                    return false
                }
            }
            return true
        }
        return foundPlace
    }

    private func makeTitle(for intent: IntentType, location: String?, maskedText: String) -> String {
        switch intent {
        case .appointment: return location.map { "\($0) 약속" } ?? "약속"
        case .account: return "송금하기"
        case .place: return location ?? "장소"
        case .todo: return String(maskedText.split(separator: "\n").first ?? "할 일")
        }
    }
}
