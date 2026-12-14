import Foundation
import NaturalLanguage
import CoreML

struct RuleBasedAnalyzer: IntentAnalyzer {
    private let hyphenAccountPattern = #"(?<!\d)(?!01[016789]-)\d{2,6}-\d{2,6}-\d{2,8}(-\d{1,3})?(?!\d)"#
    private let plainAccountPattern = #"(?<!\d)(?!01[016789])\d{10,14}(?!\d)"#
    private let bankKeywordPattern = "(카카오뱅크|토스뱅크|케이뱅크|국민은행|신한은행|우리은행|하나은행|농협은행|기업은행|새마을금고|우체국|국민|신한|우리|하나|농협|기업|토스|카카오|은행|계좌|입금|송금)"

    private let nlModel: NLModel? = nil

    func analyze(_ text: String, now: Date = Date()) -> AnalysisResult {
        // 1. 메시지 상단 타임스탬프 제거 및 줄바꿈 한글 정규화
        let cleanedLines = text.split(separator: "\n").map(String.init).filter { line in
            firstMatch(#"^(?:Today|Yesterday|\d{1,2}/\d{1,2})\s+\d{1,2}:\d{2}\s*(?:AM|PM)$"#, in: line) == nil
        }
        let bodyText = cleanedLines.joined(separator: "\n")
        let normalizedText = bodyText.replacingOccurrences(
            of: #"([가-힣])\n([가-힣])"#,
            with: "$1$2",
            options: .regularExpression
        )

        // 2. 계좌 + 은행명 + 금액 추출
        let bankMatch = firstMatch(bankKeywordPattern, in: normalizedText)?[0]
        let hasBank = bankMatch != nil
        let account: String?
        if hasBank {
            account = firstMatch(hyphenAccountPattern, in: normalizedText)?[0]
                ?? firstMatch(plainAccountPattern, in: normalizedText)?[0]
        } else {
            account = nil
        }

        let bankName: String?
        if let rawBank = bankMatch, !["은행", "계좌", "입금", "송금"].contains(rawBank) {
            bankName = rawBank.hasSuffix("은행") || rawBank.hasSuffix("뱅크") || rawBank.hasSuffix("금고") || rawBank.hasSuffix("우체국")
                ? rawBank : "\(rawBank)은행"
        } else {
            bankName = nil
        }

        let amount = firstMatch(#"(\d{1,3}(?:,\d{3})+|\d+)\s*원"#, in: normalizedText)?[0]

        // 3. 장소 + 가게명 정밀 추출 (판교동만 뜨는 현상 해결)
        let location = extractFullLocation(from: normalizedText)

        // 4. 날짜 및 의도 판별
        let date = findDate(normalizedText, now: now)
        let intent: IntentType
        if account != nil { intent = .account }
        else if date != nil { intent = .appointment }
        else if location != nil { intent = .place }
        else { intent = .todo }

        let masked = mask(text, hasBank: hasBank)

        // 5. 제목 생성
        let title: String
        if let tagMatch = firstMatch(#"(\[(?!Web발신|국외발신|국제발신)[가-힣A-Za-z0-9\s]+\]\s*[가-힣A-Za-z0-9]+)"#, in: normalizedText) {
            title = tagMatch[1].trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            switch intent {
            case .appointment:
                title = location.map { "\($0) 약속" } ?? "약속"
            case .account:
                if let b = bankName, let a = amount { title = "\(b) \(a) 송금" }
                else if let b = bankName { title = "\(b) 송금" }
                else if let a = amount { title = "\(a) 송금" }
                else { title = "송금하기" }
            case .place:
                title = location ?? "장소"
            case .todo:
                let firstLine = String(masked.split(separator: "\n").first ?? "할 일")
                title = cleanTodoTitle(firstLine)
            }
        }

        return AnalysisResult(
            intent: intent,
            title: title,
            date: date,
            location: location,
            account: account,
            bankName: bankName,
            amount: amount,
            maskedText: masked,
            confidenceScore: 0.95,
            piiMasked: masked != text
        )
    }

    /// 지역명(판교동/강남역) 뒤에 붙은 실제 가게 이름까지 끝까지 결합해서 추출
    private func extractFullLocation(from text: String) -> String? {
        // 1순위: 건물/호실 (예: ICT공학관 206호)
        if let building = firstMatch(#"[가-힣A-Za-z0-9]+(?:공학관|관|센터|빌딩|타워|캠퍼스|학교)\s*\d*호?"#, in: text)?[0] {
            return building
        }

        // 2순위: 지역(판교동, 판교역, 분당구 등) + 뒤따르는 가게명 전체
        let areaWithStorePattern = #"([가-힣A-Za-z0-9]+(?:역|동|구|로|길))(?:\s*\d+(?:번\s*출구|길|번길)?)?(?:\s+([가-힣A-Za-z0-9&·]+(?:\s+[가-힣A-Za-z0-9&·]+){0,2}))?"#
        if let m = firstMatch(areaWithStorePattern, in: text) {
            let area = m[1]
            var store = m[2].replacingOccurrences(
                of: #"\s*(?:에서|에|로|으로|어때|어때요|가자|보자|만나|앞|근처|쪽|입니다|이에요|예요)$"#,
                with: "",
                options: .regularExpression
            ).trimmingCharacters(in: .whitespacesAndNewlines)

            // 불필요한 일반 동사/시간 단어 필터링
            let stopWords = ["오늘", "내일", "모레", "오전", "오후", "저녁", "점심", "약속", "회의", "미팅"]
            if stopWords.contains(store) { store = "" }

            if !store.isEmpty {
                return "\(area) \(store)"
            }

            // "판교동"만 잡혔을 때, 문장 내 다른 곳에 가게/업종 키워드나 NLTagger 기관명이 있으면 결합
            if let storeOnly = extractStoreName(from: text), !storeOnly.contains(area) {
                return "\(area) \(storeOnly)"
            }
            return area
        }

        // 3순위: 지역명 없이 가게 이름만 있는 경우 (예: "스타벅스 판교점", "블루보틀")
        return extractStoreName(from: text)
    }

    private func extractStoreName(from text: String) -> String? {
        // 업종/지점 접미사 매칭
        let storePattern = #"[가-힣A-Za-z0-9]+(?:\s+[가-힣A-Za-z0-9]+)?(?:점|카페|커피|식당|레스토랑|베이커리|스튜디오|라운지|호텔|병원|약국|극장|공원)"#
        if let found = firstMatch(storePattern, in: text)?[0] {
            return found.replacingOccurrences(
                of: #"\s*(?:에서|에|가자|보자)$"#,
                with: "",
                options: .regularExpression
            )
        }

        // Apple 내장 NLTagger로 상호명/장소명 추출
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var detected: String?
        let options: NLTagger.Options = [.omitPunctuation, .omitWhitespace, .joinNames]
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: options) { tag, range in
            if tag == .organizationName || tag == .placeName {
                let word = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if word.count >= 2 {
                    detected = word
                    return false
                }
            }
            return true
        }
        return detected
    }

    private func cleanTodoTitle(_ rawTitle: String) -> String {
        var cleaned = rawTitle
        let deadlineChunkPattern = #"(?:(?:이번\s?주|다음\s?주|담주)\s*)?(?:[월화수목금토일]요일|\d{1,2}월\s*\d{1,2}일|오늘|내일|모레)?\s*(?:자정|정오|(?:오전|오후|아침|점심|저녁|밤)?\s*\d{1,2}(?::\d{2}|시(?:\s*\d{1,2}분|\s*반)?))\s*(?:전\s*까지|까지|마감)\s*"#
        cleaned = cleaned.replacingOccurrences(of: deadlineChunkPattern, with: "", options: .regularExpression)

        let dayOnlyDeadlinePattern = #"(?:(?:이번\s?주|다음\s?주|담주)\s*)?(?:[월화수목금토일]요일|\d{1,2}월\s*\d{1,2}일|오늘|내일|모레)\s*(?:전\s*까지|까지|마감)\s*"#
        cleaned = cleaned.replacingOccurrences(of: dayOnlyDeadlinePattern, with: "", options: .regularExpression)

        let standaloneDateTimePattern = #"(?:(?:이번\s?주|다음\s?주|담주)\s*)?(?:[월화수목금토일]요일|\d{1,2}월\s*\d{1,2}일|오늘|내일|모레)\s*(?:자정|정오|(?:오전|오후|아침|점심|저녁|밤)?\s*\d{1,2}(?::\d{2}|시(?:\s*\d{1,2}분|\s*반)?))?\s*"#
        cleaned = cleaned.replacingOccurrences(of: standaloneDateTimePattern, with: "", options: .regularExpression)

        cleaned = cleaned
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return cleaned.isEmpty ? rawTitle : cleaned
    }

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

    private func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map {
            Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? ""
        }
    }
}
