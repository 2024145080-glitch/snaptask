import AppIntents
import SwiftUI

/// 단축어에서 "스크린샷 찍기" 다음에 연결하는 동작
struct AnalyzeScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "스크린샷 분석"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "이미지", supportedTypeIdentifiers: ["public.image"])
    var image: IntentFile

    @MainActor
    func perform() async throws -> some IntentResult {
        Inbox.shared.imageData = image.data
        return .result()
    }
}

final class Inbox: ObservableObject {
    static let shared = Inbox()
    @Published var imageData: Data?
}
