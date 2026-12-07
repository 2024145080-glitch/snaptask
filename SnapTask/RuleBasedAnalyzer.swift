import Foundation
import NaturalLanguage
import CoreML

struct RuleBasedAnalyzer: IntentAnalyzer {
    private let hyphenAccountPattern = #"(?<!\d)(?!01[016789]-)\d{2,6}-\d{2,6}-\d{2,8}(-\d{1,3})?(?!\d)"#
    private let plainAccountPattern = #"(?<!\d)(?!01[016789])\d{10,14}(?!\d)"#
    private let bankKeywordPattern = "(은행|계좌|입금|송금|카카오뱅크|토스뱅크|케이뱅크|국민|신한|우리|하나|농협|기업|새마을|우체국)"

    private let nlModel: NLModel? = {
        guard let coreMLModel = try? IntentClassifier(configuration: MLModelConfiguration()).model else { return nil }
        return try? NLModel(mlModel: coreMLModel)
    }()

    func analyze(_ text: String, now: Date = Date()) -> AnalysisResult {
        let hasBank = firstMatch(bankKeywordPattern, in: text) != nil
        let account: String?
        if hasBank {
            account = firstMatch(hyphenAccountPattern, in: text)?[0]
                ?? firstMatch(plainAccountPattern, in: text)?[0]
        } else {
            account = nil
        }

        // 역/동/구 + 출구 번호 또는 뒤따르는 한글/영문 상호명(1~2단어)까지 포착 후 불필요한 조사·어미 제거
        let locationPattern = #"[가-힣A-Za-z0-9]+(?:역|동|구)(?:\s*\d+번\s*출구)?(?:\s+[가-힣A-Za-z0-9]+){0,2}"#
        let rawLocation = firstMatch(locationPattern, in: text)?[0]
        let location = rawLocation?.replacingOccurrences(
            of: #"\s*(?:에서|어때|어때요|가자|보자|앞|근처|쪽)$"#,
            with: "",
            options: .regularExpression
        )

        let date = findDate(text, now: now)

        let aiPrediction = predictIntentWithAI(text)
        let intent: IntentType
        let finalConfidence: Double

        if let ai = aiPrediction, ai.confidence >= 0.65 {
            intent = ai.intent
            finalConfidence = ai.confidence
        } else {
            if account != nil { intent = .account }
            else if date != nil { intent = .appointment }
            else if location != nil { intent = .place }
            else { intent = .todo }
            finalConfidence = 0.95
        }

        let masked = mask(text, hasBank: hasBank)

        let title: String
        switch intent {
        case .appointment:
            title = location.map { "\($0) 약속" } ?? "약속"
        case .account:
            title = "송금하기"
        case .place:
            title = location ?? "장소"
        case .todo:
            let firstLine = String(masked.split(separator: "\n").first ?? "할 일")
            title = cleanTodoTitle(firstLine)
        }

        return AnalysisResult(
            intent: intent,
            title: title,
            date: date,
            location: location,
            account: account,
            maskedText: masked,
            confidenceScore: finalConfidence,
            piiMasked: masked != text
        )
    }

    /// 할 일 제목에서 날짜·시간·마감 수식어를 깔끔하게 제거합니다.
    private func cleanTodoTitle(_ rawTitle: String) -> String {
        var cleaned = rawTitle

        // 1단계: "~까지 / ~전까지"로 끝나는 날짜·시간 수식어 덩어리 전체 제거
        let deadlineChunkPattern = #"(?:(?:이번\s?주|다음\s?주|담주)\s*)?(?:[월화수목금토일]요일|\d{1,2}월\s*\d{1,2}일|오늘|내일|모레)?\s*(?:자정|정오|(?:오전|오후|아침|점심|저녁|밤)?\s*\d{1,2}(?::\d{2}|시(?:\s*\d{1,2}분|\s*반)?))\s*(?:전\s*까지|까지|마감)\s*"#
        cleaned = cleaned.replacingOccurrences(of: deadlineChunkPattern, with: "", options: .regularExpression)

        // 2단계: 시간 없이 날짜만 "~까지"로 적힌 경우 제거
        let dayOnlyDeadlinePattern = #"(?:(?:이번\s?주|다음\s?주|담주)\s*)?(?:[월화수목금토일]요일|\d{1,2}월\s*\d{1,2}일|오늘|내일|모레)\s*(?:전\s*까지|까지|마감)\s*"#
        cleaned = cleaned.replacingOccurrences(of: dayOnlyDeadlinePattern, with: "", options: .regularExpression)

        // 3단계: "까지" 없이 문장 앞/뒤에 붙은 날짜·시간 표현 제거
        let standaloneDateTimePattern = #"(?:(?:이번\s?주|다음\s?주|담주)\s*)?(?:[월화수목금토일]요일|\d{1,2}월\s*\d{1,2}일|오늘|내일|모레)\s*(?:자정|정오|(?:오전|오후|아침|점심|저녁|밤)?\s*\d{1,2}(?::\d{2}|시(?:\s*\d{1,2}분|\s*반)?))?\s*"#
        cleaned = cleaned.replacingOccurrences(of: standaloneDateTimePattern, with: "", options: .regularExpression)

        cleaned = cleaned
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return cleaned.isEmpty ? rawTitle : cleaned
    }

    private func predictIntentWithAI(_ text: String) -> (intent: IntentType, confidence: Double)? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let nlModel = nlModel,
              let label = nlModel.predictedLabel(for: cleaned) else { return nil }

        let confidence = nlModel.predictedLabelHypotheses(for: cleaned, maximumCount: 1)[label] ?? 0.0
        switch label {
        case "APPOINTMENT_SCHEDULE": return (.appointment, confidence)
        case "BANK_TRANSFER": return (.account, confidence)
        case "PLACE": return (.place, confidence)
        case "TODO": return (.todo, confidence)
        default: return nil
        }
    }

    /// "2026년 12월 7일" 같은 연도 표기 줄(메모 작성일 등)은 건너뛰고, 줄 단위로 날짜와 시간을 찾습니다.
    func findDate(_ text: String, now: Date) -> Date? {
        let lines = text.split(separator: "\n").map(String.init)
        let candidates = lines.filter {
            firstMatch(#"\d{4}\s?년|\d{4}[./-]\d{1,2}[./-]\d{1,2}"#, in: $0) == nil
        }
        for line in candidates {
            if let d = parseDate(line, now: now) { return d }
        }
        if !candidates.isEmpty {
            return parseDate(candidates.joined(separator: " "), now: now)
        }
        return nil
    }

    func mask(_ text: String, hasBank: Bool = true) -> String {
        var out = text
        var rules: [(String, String)] = [
            (#"(?<!\d)\d{6}\s?-\s?[1-8]\d{6}(?!\d)"#, "[주민번호]"),
            (#"(?<!\d)(\d{4}[- ]){3}\d{4}(?!\d)"#, "[카드번호]"),
            (#"(?<!\d)01[016789][- .]?\d{3,4}[- .]?\d{4}(?!\d)"#, "[전화번호]"),
            (#"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, "[이메일]")
        ]
        if hasBank {
            rules.append((hyphenAccountPattern, "[계좌번호]"))
            rules.append((plainAccountPattern, "[계좌번호]"))
        }
        for (pattern, replacement) in rules {
            out = out.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return out
    }

    /// 지원: "10월 9일", "내일", "모레", "(이번 주|다음 주) 금요일" + "저녁 7시 30분", "19시", "자정", "정오", 시간 단독("밤 12시 반")
    func parseDate(_ text: String, now: Date) -> Date? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        cal.firstWeekday = 2
        let today = cal.startOfDay(for: now)
        var day: Date?
        var hasExplicitDay = true

        if let m = firstMatch(#"(\d{1,2})월\s*(\d{1,2})일"#, in: text),
           let month = Int(m[1]), let d = Int(m[2]) {
            var c = DateComponents(year: cal.component(.year, from: now), month: month, day: d)
            day = cal.date(from: c)
            if let found = day, found < today {
                c.year! += 1
                day = cal.date(from: c)
            }
        } else if text.contains("모레") {
            day = cal.date(byAdding: .day, value: 2, to: today)
        } else if text.contains("내일") {
            day = cal.date(byAdding: .day, value: 1, to: today)
        } else if let m = firstMatch(#"(다음\s?주|담주|이번\s?주)?\s*([월화수목금토일])요일"#, in: text) {
            let target = Array("월화수목금토일").firstIndex(of: Character(m[2]))!
            let current = (cal.component(.weekday, from: today) + 5) % 7
            var diff = target - current
            if m[1].hasPrefix("다") || m[1].hasPrefix("담") { diff += 7 }
            else if diff < 0 { diff += 7 }
            day = cal.date(byAdding: .day, value: diff, to: today)
        } else if text.contains("오늘") {
            day = today
        } else {
            day = today
            hasExplicitDay = false
        }

        guard let base = day else { return nil }

        var hour = 0
        var minute = 0

        if text.contains("자정") {
            hour = 23
            minute = 59
        } else if text.contains("정오") {
            hour = 12
            minute = 0
        } else if let t = firstMatch(#"(오전|오후|아침|점심|저녁|밤)?\s*(\d{1,2})(?:시(?!간)\s*(?:(\d{1,2})분|(반))?|:(\d{2}))"#, in: text),
                  var h = Int(t[2]), h < 24 {
            if ["오후", "저녁", "밤"].contains(t[1]) {
                if h == 12 { h = 0 }
                else if h < 12 { h += 12 }
            }
            if t[1] == "점심", h < 6 { h += 12 }
            hour = h
            minute = Int(t[3]) ?? Int(t[5]) ?? (t[4].isEmpty ? 0 : 30)
        } else {
            return nil
        }

        guard var resultDate = cal.date(bySettingHour: hour, minute: minute, second: 0, of: base) else { return nil }

        if !hasExplicitDay && resultDate < now {
            resultDate = cal.date(byAdding: .day, value: 1, to: resultDate) ?? resultDate
        }

        return resultDate
    }

    /// [전체, 그룹1, 그룹2 ...] (없는 그룹은 빈 문자열)
    private func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map {
            Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? ""
        }
    }
}
