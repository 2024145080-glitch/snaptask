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
        let fileURL = url
        Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: fileURL),
                  let saved = try? JSONDecoder().decode([Record].self, from: data) else { return }
            await MainActor.run {
                self.records = saved
            }
        }
    }

    func add(_ r: AnalysisResult) {
        let analyzer = RuleBasedAnalyzer()
        var tags = [r.intent.label]
        let keywords = ["카페": ["카페", "커피"], "식사": ["식당", "맛집", "점심", "저녁 먹"],
                        "회의": ["회의", "미팅"], "과제": ["과제", "제출", "마감"],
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
        let snapshot = records
        let fileURL = url
        Task.detached(priority: .background) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        }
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
            ForEach(filtered) { record in
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.title).font(.headline)
                    Text(record.tags.map { "#\($0)" }.joined(separator: " ")).font(.caption)
                    Text(record.text).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            .onDelete { offsets in store.delete(ids: offsets.map { filtered[$0].id }) }
        }
        .searchable(text: $query, prompt: "단어나 태그로 검색")
        .navigationTitle("기록")
    }
}
