import SwiftUI

struct Record: Codable, Identifiable {
    var id = UUID()
    var createdAt = Date()
    var title: String
    var tags: [String]
    var text: String
}

@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()
    @Published private(set) var records: [Record] = []
    private let url = URL.documentsDirectory.appending(path: "history.json")

    private init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([Record].self, from: data) {
            records = saved
        }
    }

    func add(_ r: AnalysisResult) {
        let analyzer = RuleBasedAnalyzer()
        var tags = [r.intent.label]
        if r.piiMasked { tags.append("개인정보보호") }
        let keywords = ["카페": ["카페", "커피"], "식사": ["식당", "맛집", "점심", "저녁 먹"],
                        "회의": ["회의", "미팅"], "과제": ["과제", "제출", "마감", "기말고사"],
                        "송금": ["입금", "송금"]]
        for (tag, words) in keywords where words.contains(where: { r.maskedText.contains($0) }) {
            tags.append(tag)
        }
        records.insert(Record(title: analyzer.mask(r.title), tags: tags, text: r.maskedText), at: 0)
        save()
    }

    func delete(ids: [UUID]) {
        records.removeAll { ids.contains($0.id) }
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}

struct HistoryView: View {
    @ObservedObject private var store = HistoryStore.shared
    @State private var query = ""

    private var filtered: [Record] {
        let words = query.split(separator: " ").map(String.init)
        return store.records.filter { record in
            let all = ([record.title, record.text] + record.tags).joined(separator: " ")
            return words.allSatisfy { all.localizedCaseInsensitiveContains($0) }
        }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("온디바이스 보안 요약")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("총 \(store.records.count)건 분석 · 민감정보 자동 마스킹 적용됨")
                            .font(.subheadline.bold())
                    }
                    Spacer()
                    Image(systemName: "lock.shield.fill")
                        .font(.title2)
                        .foregroundStyle(.green)
                }
            }

            ForEach(filtered) { record in
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.title).font(.headline)
                    Text(record.tags.map { "#\($0)" }.joined(separator: " "))
                        .font(.caption)
                        .foregroundStyle(.blue)
                    Text(record.text).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            .onDelete { offsets in store.delete(ids: offsets.map { filtered[$0].id }) }
        }
        .searchable(text: $query, prompt: "단어나 태그로 검색")
        .navigationTitle("기록")
    }
}
