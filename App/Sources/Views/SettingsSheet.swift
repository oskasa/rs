import SwiftUI
import WebKit
import UserNotifications
import PocketRisuCore

/// Opened with a three-finger long press so nothing covers the PocketRisu page.
struct SettingsSheet: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var passwordInput = ""
    @State private var passwordStatus: String?
    @State private var isChecking = false
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var cacheCleared = false

    var body: some View {
        NavigationStack {
            Form {
                Section("서버") {
                    LabeledContent("주소", value: settings.serverURL?.absoluteString ?? "없음")
                    Button("새로고침") {
                        WebHost.shared.reload()
                        dismiss()
                    }
                    Button("주소 바꾸기") {
                        settings.forgetCurrentServer()
                        dismiss()
                    }
                }

                Section {
                    SecureField(settings.hasPassword ? "저장됨 · 바꾸려면 새로 입력" : "PocketRisu 비밀번호", text: $passwordInput)
                        .textContentType(.password)
                    Button {
                        checkPassword()
                    } label: {
                        HStack {
                            Text("저장 및 확인")
                            if isChecking { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(isChecking || (passwordInput.isEmpty && !settings.hasPassword))
                    if let passwordStatus {
                        Text(passwordStatus).font(.footnote)
                    }
                    LabeledContent("알림 권한", value: notificationLabel)
                    if notificationStatus == .notDetermined {
                        Button("알림 권한 요청") { requestNotifications() }
                    } else if notificationStatus == .denied {
                        Button("설정 앱에서 켜기") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                } header: {
                    Text("응답 알림")
                } footer: {
                    Text("알림은 PocketRisu의 Server-Side Requests가 켜져 있을 때만 와요. 다른 앱이 소리를 독점하면 그동안 알림이 늦을 수 있어요. 비밀번호는 이 폰의 키체인에만 저장돼요.")
                }

                Section {
                    Button(cacheCleared ? "비웠어요" : "캐시 비우기") { clearCache() }
                        .disabled(cacheCleared)
                } header: {
                    Text("웹 데이터")
                } footer: {
                    Text("로그인 상태는 유지돼요.")
                }

                Section("정보") {
                    LabeledContent("버전", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-")
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task { await refreshNotificationStatus() }
    }

    private var notificationLabel: String {
        switch notificationStatus {
        case .authorized, .provisional, .ephemeral: return "켜짐"
        case .denied: return "꺼짐"
        default: return "아직 묻지 않음"
        }
    }

    private func checkPassword() {
        if !passwordInput.isEmpty { settings.password = passwordInput }
        passwordInput = ""
        isChecking = true
        passwordStatus = nil
        Task {
            defer { isChecking = false }
            do {
                try await settings.makeClient()?.verifyPassword()
                passwordStatus = "✅ 확인됐어요. 백그라운드에서 응답이 끝나면 알려 드릴게요."
            } catch let error as ServerError {
                passwordStatus = "⚠️ " + error.koreanMessage
            } catch {
                passwordStatus = "⚠️ " + ServerError.unreachable.koreanMessage
            }
        }
    }

    private func requestNotifications() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            await refreshNotificationStatus()
        }
    }

    private func refreshNotificationStatus() async {
        notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func clearCache() {
        let types: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
            cacheCleared = true
        }
    }
}
