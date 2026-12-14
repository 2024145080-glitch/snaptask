import SwiftUI
import PhotosUI
import Photos

struct ContentView: View {
    @ObservedObject private var inbox = Inbox.shared
    @State private var picked: PhotosPickerItem?
    @State private var result: AnalysisResult?
    @State private var editableTitle = ""
    @State private var editableLocation = ""
    @State private var editableDate = Date()
    @State private var hasDate = false
    @State private var selectedReminder: ReminderOption = .thirtyMinutes
    @State private var status = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    headerBanner
                    actionInputCards

                    if busy {
                        loadingCard
                    }

                    if let r = result {
                        analysisResultCard(r)
                        quickActionCard(r)
                        securityMaskingCard(r)
                    } else if !busy {
                        emptyGuideCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("SnapTask")
            .toolbar {
                NavigationLink {
                    HistoryView()
                } label: {
                    Label("기록", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline.weight(.semibold))
                }
            }
            .overlay(alignment: .bottom) {
                if !status.isEmpty {
                    toastBanner(status)
                }
            }
        }
        .onChange(of: picked) { item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self) {
                    await analyze(data)
                }
            }
        }
        .onReceive(inbox.$imageData) { data in
            guard let data else { return }
            inbox.imageData = nil
            Task { await analyze(data) }
        }
    }

    private var headerBanner: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(LinearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 48, height: 48)
                Image(systemName: "text.viewfinder")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("스크린샷 속 일상을 바로 실행")
                    .font(.headline)
                Text("약속·계좌·장소를 AI가 인식하고 개인정보는 안전하게 보호합니다")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var actionInputCards: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $picked, matching: .images) {
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.title2)
                        .foregroundStyle(.blue)
                    Text("앨범에서 선택")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }

            Button {
                Task { await loadLatest() }
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.title2)
                        .foregroundStyle(.indigo)
                    Text("최근 스크린샷")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
    }

    private var loadingCard: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text("온디바이스 AI가 텍스트와 의도를 분석하고 있어요...")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var emptyGuideCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "hand.tap")
                .font(.largeTitle)
                .foregroundStyle(.secondary.opacity(0.6))
            Text("분석할 스크린샷을 선택해 보세요")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Text("• 약속 문자/카톡 → 캘린더·알림 예약 & 지도 길찾기\n• 계좌번호 안내 → 토스·카카오뱅크 송금 연결")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func analysisResultCard(_ r: AnalysisResult) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(r.intent.label, systemImage: intentIcon(r.intent))
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(intentColor(r.intent).opacity(0.15))
                    .foregroundStyle(intentColor(r.intent))
                    .clipShape(Capsule())

                Spacer()

                Text("탭하여 수정 가능")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            TextField("제목을 입력하세요", text: $editableTitle)
                .font(.title3.bold())
                .padding(10)
                .background(Color(.systemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "calendar")
                        .foregroundStyle(.blue)
                        .frame(width: 20)

                    if hasDate {
                        DatePicker(
                            "",
                            selection: $editableDate,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .labelsHidden()
                        .environment(\.locale, Locale(identifier: "ko_KR"))

                        Spacer()

                        Button {
                            hasDate = false
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Button("날짜 및 시간 추가") {
                            editableDate = Date()
                            hasDate = true
                        }
                        .font(.subheadline)
                        .foregroundStyle(.blue)
                        Spacer()
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))

                if hasDate {
                    HStack {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(.orange)
                            .frame(width: 20)
                        Text("미리 알림")
                            .font(.subheadline)
                        Spacer()
                        Picker("알림 시간", selection: $selectedReminder) {
                            ForEach(ReminderOption.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(.systemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }

            HStack(spacing: 10) {
                Image(systemName: "mappin.and.ellipse")
                    .foregroundStyle(.red)
                    .frame(width: 20)
                TextField("장소 또는 가게명 입력", text: $editableLocation)
                    .font(.subheadline)
            }
            .padding(10)
            .background(Color(.systemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            if r.account != nil || r.bankName != nil || r.amount != nil {
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.bankName ?? "계좌 이체 정보")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(r.amount ?? "금액 미지정")
                            .font(.headline.bold())
                    }
                    Spacer()
                    Label("계좌 감지됨", systemImage: "checkmark.seal.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                }
                .padding(12)
                .background(Color.green.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func quickActionCard(_ r: AnalysisResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("원클릭 실행")
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)

            if hasDate {
                Button {
                    Task {
                        var updated = r
                        updated.title = editableTitle
                        updated.date = editableDate
                        updated.location = editableLocation.isEmpty ? nil : editableLocation
                        do {
                            let msg = try await ActionService.addToCalendar(updated, reminder: selectedReminder)
                            showToast(msg)
                        } catch {
                            showToast(error.localizedDescription)
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: "calendar.badge.plus")
                        Text(selectedReminder == .none ? "캘린더에 일정 등록하기" : "캘린더 등록 + " + selectedReminder.rawValue + " 알림 예약")
                            .fontWeight(.semibold)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .background(Color.blue)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }

            if !editableLocation.trimmingCharacters(in: .whitespaces).isEmpty {
                HStack(spacing: 10) {
                    Button {
                        ActionService.openMap(editableLocation, provider: .naver)
                    } label: {
                        HStack {
                            Image(systemName: "map.fill")
                            Text("네이버지도")
                                .fontWeight(.bold)
                        }
                        .font(.subheadline)
                        .padding(.vertical, 13)
                        .frame(maxWidth: .infinity)
                        .background(Color(red: 0.01, green: 0.78, blue: 0.35))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    Button {
                        ActionService.openMap(editableLocation, provider: .kakao)
                    } label: {
                        HStack {
                            Image(systemName: "location.fill")
                            Text("카카오맵")
                                .fontWeight(.bold)
                        }
                        .font(.subheadline)
                        .padding(.vertical, 13)
                        .frame(maxWidth: .infinity)
                        .background(Color(red: 0.99, green: 0.89, blue: 0.0))
                        .foregroundStyle(.black)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }

            if r.account != nil {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            let msg = ActionService.openTransferApp(r, app: .toss)
                            showToast(msg)
                        } label: {
                            HStack {
                                Image(systemName: "paperplane.fill")
                                Text("토스로 송금")
                                    .fontWeight(.bold)
                            }
                            .font(.subheadline)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity)
                            .background(Color(red: 0.0, green: 0.39, blue: 1.0))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }

                        Button {
                            let msg = ActionService.openTransferApp(r, app: .kakaobank)
                            showToast(msg)
                        } label: {
                            HStack {
                                Image(systemName: "banknote.fill")
                                Text("카카오뱅크")
                                    .fontWeight(.bold)
                            }
                            .font(.subheadline)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity)
                            .background(Color(red: 0.99, green: 0.89, blue: 0.0))
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }

                    Button {
                        let msg = ActionService.openTransferApp(r, app: .general)
                        showToast(msg)
                    } label: {
                        HStack {
                            Image(systemName: "doc.on.doc")
                            Text("계좌번호만 안전 복사 (2분 뒤 클립보드 자동 삭제)")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(Color(.systemGroupedBackground))
                        .foregroundStyle(.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func securityMaskingCard(_ r: AnalysisResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("온디바이스 개인정보 마스킹 완료", systemImage: "lock.shield.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.green)
                Spacer()
            }
            Text(r.maskedText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.systemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func toastBanner(_ message: String) -> some View {
        Text(message)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.black.opacity(0.85))
            .clipShape(Capsule())
            .shadow(radius: 6)
            .padding(.bottom, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func showToast(_ message: String) {
        withAnimation { status = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            withAnimation {
                if status == message { status = "" }
            }
        }
    }

    private func intentIcon(_ intent: IntentType) -> String {
        switch intent {
        case .appointment: return "calendar"
        case .account: return "wonsign.circle.fill"
        case .place: return "mappin.and.ellipse"
        case .todo: return "checkmark.circle.fill"
        }
    }

    private func intentColor(_ intent: IntentType) -> Color {
        switch intent {
        case .appointment: return .blue
        case .account: return .green
        case .place: return .orange
        case .todo: return .purple
        }
    }

    private func analyze(_ data: Data) async {
        busy = true
        status = ""
        result = nil
        defer { busy = false }
        do {
            let text = try await OCRService.recognize(data)
            if text.isEmpty { showToast("글자를 찾지 못했어요.") }
            else {
                let analyzed = RuleBasedAnalyzer().analyze(text)
                result = analyzed
                editableTitle = analyzed.title
                editableLocation = analyzed.location ?? ""
                if let d = analyzed.date {
                    editableDate = d
                    hasDate = true
                } else {
                    editableDate = Date()
                    hasDate = false
                }
                HistoryStore.shared.add(analyzed)
            }
        } catch {
            showToast(error.localizedDescription)
        }
    }

    private func loadLatest() async {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard auth == .authorized || auth == .limited else { showToast("사진 권한이 필요해요."); return }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "(mediaSubtypes & %d) != 0",
                                        PHAssetMediaSubtype.photoScreenshot.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 1
        guard let asset = PHAsset.fetchAssets(with: .image, options: options).firstObject else {
            showToast("스크린샷이 없어요.")
            return
        }
        let request = PHImageRequestOptions()
        request.isNetworkAccessAllowed = false
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: request) { data, _, _, _ in
            Task { @MainActor in
                if let data { await analyze(data) }
                else { showToast("이미지를 불러오지 못했어요.") }
            }
        }
    }
}
