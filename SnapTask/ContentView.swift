import SwiftUI
import PhotosUI
import Photos

struct ContentView: View {
    @ObservedObject private var inbox = Inbox.shared
    @State private var picked: PhotosPickerItem?
    @State private var previewImage: UIImage?
    @State private var result: AnalysisResult?
    @State private var status = ""
    @State private var busy = false
    @State private var remind = true
    @State private var minutesBefore = 60

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        // 1. 상단 스캔 액션 버튼 카드 (2단 그리드)
                        scanActionHeader

                        // 2. 분석 로딩 인디케이터
                        if busy {
                            SnapCard {
                                HStack(spacing: 12) {
                                    ProgressView()
                                        .tint(.blue)
                                    Text("스크린샷에서 핵심 정보를 추출하고 있어요...")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 8)
                            }
                        }

                        // 3. 분석 결과 카드 영역
                        if let r = Binding($result) {
                            resultCards(r)
                        } else if !busy {
                            emptyGuideCard
                        }

                        // 4. 상태 알림 배너
                        if !status.isEmpty {
                            HStack(spacing: 10) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.blue)
                                Text(status)
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .padding(14)
                            .background(Color.blue.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("SnapTask")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        HistoryView()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "clock.arrow.circlepath")
                            Text("기록")
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
            }
        }
        .onChange(of: picked) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await analyze(data)
                }
                await MainActor.run { picked = nil }
            }
        }
        .onReceive(inbox.$imageData) { data in
            guard let data else { return }
            inbox.imageData = nil
            Task { await analyze(data) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                await loadLatest()
            }
        }
    }

    // MARK: - 상단 2단 스캔 버튼
    private var scanActionHeader: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $picked, matching: .images) {
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.blue)
                        .frame(width: 44, height: 44)
                        .background(Color.blue.opacity(0.12))
                        .clipShape(Circle())

                    Text("사진에서 선택")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 3)
            }

            Button {
                Task { await loadLatest() }
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: "viewfinder")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.indigo)
                        .frame(width: 44, height: 44)
                        .background(Color.indigo.opacity(0.12))
                        .clipShape(Circle())

                    Text("최근 스크린샷 분석")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 3)
            }
        }
    }

    // MARK: - 초기 빈 상태 안내 카드
    private var emptyGuideCard: some View {
        SnapCard {
            VStack(spacing: 12) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 36))
                    .foregroundStyle(.blue.gradient)
                    .padding(.top, 8)

                Text("스크린샷을 찍거나 불러오세요")
                    .font(.headline)

                Text("약속 일정, 계좌번호 송금, 방문할 장소, 할 일을\n온디바이스 AI가 자동으로 분류해 정리해 드려요.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - 분석 결과 카드 섹션
    @ViewBuilder
    private func resultCards(_ r: Binding<AnalysisResult>) -> some View {
        let style = intentStyle(for: r.wrappedValue.intent)

        // 카드 1: AI 분석 요약 + 수정 폼
        SnapCard {
            HStack(alignment: .center) {
                IntentBadge(title: r.wrappedValue.intent.label, icon: style.icon, color: style.color)
                Spacer()
                Text("수정 가능")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let image = previewImage {
                HStack(spacing: 12) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 54, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 4) {
                        Text("인식된 핵심 제목")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("제목 입력", text: titleBinding)
                            .font(.headline)
                    }
                }
                .padding(10)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("제목")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("제목 입력", text: titleBinding)
                        .font(.headline)
                        .padding(12)
                        .background(Color(.tertiarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            Divider()

            // 날짜 & 시간
            HStack {
                Label("날짜", systemImage: "calendar")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if result?.date != nil {
                    DatePicker("", selection: dateBinding, displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                } else {
                    Button {
                        result?.date = Date().addingTimeInterval(3600)
                    } label: {
                        Text("+ 날짜 직접 지정")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(style.color)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(style.color.opacity(0.1))
                            .clipShape(Capsule())
                    }
                }
            }

            // 장소
            HStack(spacing: 10) {
                Label("장소", systemImage: "mappin.and.ellipse")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                TextField("장소 입력 (선택)", text: locationBinding)
                    .font(.subheadline)
                    .multilineTextAlignment(.trailing)
            }
        }

        // 카드 2: 알림 설정 카드
        if result?.date != nil {
            SnapCard {
                Toggle(isOn: $remind) {
                    Label("약속 전에 알림 받기", systemImage: "bell.badge.fill")
                        .font(.subheadline.weight(.medium))
                }
                .tint(style.color)

                if remind {
                    Divider()
                    HStack {
                        Text("알림 시간")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("알림 시간", selection: $minutesBefore) {
                            Text("10분 전").tag(10)
                            Text("30분 전").tag(30)
                            Text("1시간 전").tag(60)
                            Text("하루 전").tag(1440)
                        }
                        .pickerStyle(.menu)
                        .tint(style.color)
                    }
                }
            }
        }

        // 카드 3: 주요 실행 버튼 (CTA)
        VStack(spacing: 10) {
            if result?.date != nil {
                PrimaryActionButton(
                    title: remind ? "캘린더 등록 + 알림 예약" : "캘린더에 등록",
                    icon: "calendar.badge.plus",
                    color: style.color
                ) {
                    if let current = result {
                        Task { await register(current) }
                    }
                }
            }

            if let place = result?.location, !place.isEmpty {
                PrimaryActionButton(
                    title: "지도에서 위치 찾기",
                    icon: "map.fill",
                    color: .orange
                ) {
                    ActionService.openMap(place)
                }
            }

            if let account = result?.account {
                PrimaryActionButton(
                    title: "계좌번호 복사하기",
                    icon: "doc.on.doc.fill",
                    color: .green
                ) {
                    ActionService.copy(account)
                    result?.account = nil
                    status = "계좌번호를 복사했어요. 은행 앱에 붙여넣으세요. (보안을 위해 2분 후 자동 삭제됩니다)"
                }
            }
        }

        // 카드 4: 마스킹된 인식 텍스트
        SnapCard {
            HStack {
                Label("마스킹된 인식 텍스트", systemImage: "lock.shield.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if r.wrappedValue.piiMasked {
                    Text("개인정보 보호됨")
                        .font(.caption2.bold())
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.12))
                        .clipShape(Capsule())
                }
            }

            Text(r.wrappedValue.maskedText)
                .font(.footnote)
                .foregroundStyle(.primary)
                .lineSpacing(4)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // 의도별 컬러 & 아이콘 매핑
    private func intentStyle(for intent: IntentType) -> (icon: String, color: Color) {
        switch intent {
        case .appointment: return ("calendar", .blue)
        case .account: return ("wonsign.circle.fill", .green)
        case .place: return ("mappin.circle.fill", .orange)
        case .todo: return ("checkmark.circle.fill", .purple)
        }
    }

    // nil 안전 바인딩 (화면 전환 시 크래시 방지)
    private var titleBinding: Binding<String> {
        Binding(
            get: { result?.title ?? "" },
            set: { result?.title = $0 }
        )
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { result?.date ?? Date() },
            set: { result?.date = $0 }
        )
    }

    private var locationBinding: Binding<String> {
        Binding(
            get: { result?.location ?? "" },
            set: { result?.location = $0.isEmpty ? nil : $0 }
        )
    }

    @MainActor
    private func register(_ r: AnalysisResult) async {
        var messages: [String] = []
        do { messages.append(try await ActionService.addToCalendar(r)) }
        catch { messages.append(error.localizedDescription) }

        if remind, let date = r.date {
            do {
                messages.append(try await NotificationService.schedule(
                    title: r.title, body: r.location ?? "곧 일정이 있어요",
                    eventDate: date, minutesBefore: minutesBefore))
            } catch { messages.append(error.localizedDescription) }
        }
        status = messages.joined(separator: "\n")
    }

    @MainActor
    private func analyze(_ data: Data) async {
        busy = true
        status = ""
        previewImage = UIImage(data: data)
        defer { busy = false }
        do {
            let text = try await OCRService.recognize(data)
            if text.isEmpty {
                result = nil
                status = "글자를 찾지 못했어요."
            } else {
                let analyzed = RuleBasedAnalyzer().analyze(text)
                result = analyzed
                HistoryStore.shared.add(analyzed)
            }
        } catch {
            result = nil
            status = error.localizedDescription
        }
    }

    @MainActor
    private func loadLatest() async {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard auth == .authorized || auth == .limited else { status = "사진 권한이 필요해요."; return }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "(mediaSubtypes & %d) != 0",
                                        PHAssetMediaSubtype.photoScreenshot.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 1
        guard let asset = PHAsset.fetchAssets(with: .image, options: options).firstObject else {
            status = "스크린샷이 없어요."
            return
        }
        let request = PHImageRequestOptions()
        request.isNetworkAccessAllowed = false
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: request) { data, _, _, _ in
            Task { @MainActor in
                if let data { await analyze(data) }
                else { status = "이미지를 불러오지 못했어요." }
            }
        }
    }
}

// MARK: - 전용 디자인 컴포넌트

struct SnapCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 4)
    }
}

struct IntentBadge: View {
    let title: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.bold())
            Text(title)
                .font(.caption.bold())
        }
        .foregroundStyle(color)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
    }
}

struct PrimaryActionButton: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.headline)
                Text(title)
                    .font(.headline)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(color.gradient)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: color.opacity(0.3), radius: 8, x: 0, y: 4)
        }
    }
}
