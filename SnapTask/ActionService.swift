import EventKit
import UIKit
import UserNotifications

enum MapProvider {
    case apple, naver, kakao
}

enum TransferApp {
    case toss, kakaobank, general
}

enum ReminderOption: String, CaseIterable, Identifiable {
    case none = "알림 없음"
    case tenMinutes = "10분 전"
    case thirtyMinutes = "30분 전"
    case oneHour = "1시간 전"
    case oneDay = "하루 전"

    var id: String { rawValue }

    var secondsBefore: TimeInterval? {
        switch self {
        case .none: return nil
        case .tenMinutes: return 10 * 60
        case .thirtyMinutes: return 30 * 60
        case .oneHour: return 60 * 60
        case .oneDay: return 24 * 60 * 60
        }
    }
}

enum ActionService {
    static func addToCalendar(_ result: AnalysisResult, reminder: ReminderOption = .thirtyMinutes) async throws -> String {
        guard let date = result.date else { return "날짜를 찾지 못했어요." }
        let store = EKEventStore()

        let granted = try await store.requestAccess(to: .event)
        guard granted else { return "캘린더 권한이 필요해요." }

        let event = EKEvent(eventStore: store)
        event.title = result.title
        event.startDate = date
        event.endDate = date.addingTimeInterval(3600)
        event.location = result.location
        event.calendar = store.defaultCalendarForNewEvents

        if let offset = reminder.secondsBefore {
            event.addAlarm(EKAlarm(relativeOffset: -offset))
        }

        try store.save(event, span: .thisEvent)

        if let offset = reminder.secondsBefore {
            let notifSaved = await scheduleNotification(
                title: result.title,
                location: result.location,
                eventDate: date,
                secondsBefore: offset
            )
            if notifSaved {
                return "캘린더 등록 및 " + reminder.rawValue + " 알림 예약 완료!"
            }
        }
        return "캘린더에 일정을 등록했어요."
    }

    static func scheduleNotification(title: String, location: String?, eventDate: Date, secondsBefore: TimeInterval) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return false }

        let triggerDate = eventDate.addingTimeInterval(-secondsBefore)
        let finalFireDate = triggerDate > Date() ? triggerDate : Date().addingTimeInterval(5)

        let content = UNMutableNotificationContent()
        content.title = "곧 일정이 시작돼요: " + title
        let timeStr = eventDate.formatted(date: .omitted, time: .shortened)
        if let loc = location, !loc.isEmpty {
            content.body = "장소: " + loc + " (" + timeStr + ")"
        } else {
            content.body = "예정 시간: " + timeStr
        }
        content.sound = .default

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: finalFireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)

        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    @MainActor
    static func openMap(_ query: String, provider: MapProvider = .naver) {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        switch provider {
        case .naver:
            if let appURL = URL(string: "nmap://search?query=" + encoded + "&appname=com.snaptask.app"),
               UIApplication.shared.canOpenURL(appURL) {
                UIApplication.shared.open(appURL)
            } else if let webURL = URL(string: "https://m.map.naver.com/search2/search.naver?query=" + encoded) {
                UIApplication.shared.open(webURL)
            }
        case .kakao:
            if let appURL = URL(string: "kakaomap://search?q=" + encoded),
               UIApplication.shared.canOpenURL(appURL) {
                UIApplication.shared.open(appURL)
            } else if let webURL = URL(string: "https://m.map.kakao.com/actions/searchView?q=" + encoded) {
                UIApplication.shared.open(webURL)
            }
        case .apple:
            var c = URLComponents(string: "https://maps.apple.com/")!
            c.queryItems = [URLQueryItem(name: "q", value: query)]
            if let url = c.url { UIApplication.shared.open(url) }
        }
    }

    @MainActor
    static func copy(_ text: String) {
        UIPasteboard.general.setItems([["public.utf8-plain-text": text]],
                                      options: [.localOnly: true,
                                                .expirationDate: Date().addingTimeInterval(120)])
    }

    @MainActor
    static func openTransferApp(_ result: AnalysisResult, app: TransferApp) -> String {
        let copyTarget = [result.bankName, result.account].compactMap { $0 }.joined(separator: " ")
        let finalCopy = copyTarget.isEmpty ? (result.account ?? "") : copyTarget
        copy(finalCopy)

        switch app {
        case .toss:
            if let url = URL(string: "supertoss://"), UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url)
                return "계좌 복사 완료! 토스 앱을 실행합니다."
            } else if let web = URL(string: "https://toss.im") {
                UIApplication.shared.open(web)
                return "계좌(" + finalCopy + ") 복사 완료! (2분 후 자동 만료)"
            }
        case .kakaobank:
            if let url = URL(string: "kakaobank://"), UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url)
                return "계좌 복사 완료! 카카오뱅크를 실행합니다."
            } else if let web = URL(string: "https://www.kakaobank.com") {
                UIApplication.shared.open(web)
                return "계좌(" + finalCopy + ") 복사 완료! (2분 후 자동 만료)"
            }
        case .general:
            return "안전 복사 완료! 은행 앱에 붙여넣으세요. (2분 후 자동 삭제)"
        }
        return "계좌번호를 복사했어요."
    }
}
