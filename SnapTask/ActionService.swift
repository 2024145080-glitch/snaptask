import EventKit
import UIKit
import UserNotifications

enum ActionService {
    static func addToCalendar(_ result: AnalysisResult) async throws -> String {
        guard let date = result.date else { return "날짜를 찾지 못했어요." }
        let store = EKEventStore()
        guard try await store.requestAccess(to: .event) else { return "캘린더 권한이 필요해요." }

        let event = EKEvent(eventStore: store)
        event.title = result.title
        event.startDate = date
        event.endDate = date.addingTimeInterval(3600)
        event.location = result.location
        event.calendar = store.defaultCalendarForNewEvents
        try store.save(event, span: .thisEvent)
        return "캘린더에 등록했어요."
    }

    
    @MainActor
    static func openMap(_ query: String) {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query

        if let naverURL = URL(string: "nmap://search?query=\(encoded)&appname=com.snaptask.app"),
           UIApplication.shared.canOpenURL(naverURL) {
            UIApplication.shared.open(naverURL)
            return
        }
        if let kakaoURL = URL(string: "kakaomap://search?q=\(encoded)"),
           UIApplication.shared.canOpenURL(kakaoURL) {
            UIApplication.shared.open(kakaoURL)
            return
        }
        var c = URLComponents(string: "https://maps.apple.com/")!
        c.queryItems = [URLQueryItem(name: "q", value: query)]
        if let url = c.url { UIApplication.shared.open(url) }
    }

    static func copy(_ text: String) {
        UIPasteboard.general.setItems(
            [["public.utf8-plain-text": text]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)]
        )
    }
}

enum NotificationService {
    /// 약속 시각의 `minutesBefore`분 전에 알림을 예약합니다.
    static func schedule(title: String, body: String, eventDate: Date, minutesBefore: Int) async throws -> String {
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
            return "알림 권한이 필요해요."
        }
        let fireDate = eventDate.addingTimeInterval(TimeInterval(-minutesBefore * 60))
        guard fireDate > Date() else { return "알림 시각이 이미 지나서 알림은 만들지 않았어요." }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger))
        return "알림을 예약했어요."
    }
}
