import SwiftUI
import PocketRisuCore

/// First screen: one address field and a Connect button.
struct ConnectView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var address = ""
    @State private var isConnecting = false
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Spacer(minLength: 60)

                VStack(spacing: 6) {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                    Text("PocketRisu")
                        .font(.largeTitle.bold())
                    Text("노트북의 PocketRisu 서버에 연결해요")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    Text("서버 주소")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)

                    TextField("예: 192.168.0.5 또는 Tailscale 주소", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit(connect)
                        .padding(12)
                        .background(Theme.pageBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    if !settings.recentURLs.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("최근 주소")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ForEach(settings.recentURLs, id: \.self) { url in
                                Button {
                                    address = url.absoluteString
                                    connect()
                                } label: {
                                    Label(url.absoluteString, systemImage: "clock.arrow.circlepath")
                                        .font(.callout)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }

                    if let errorText {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button(action: connect) {
                        HStack {
                            if isConnecting { ProgressView().tint(.white) }
                            Text(isConnecting ? "연결 중…" : "연결")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isConnecting || address.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .card()

                VStack(alignment: .leading, spacing: 8) {
                    Label("연결한 뒤 PocketRisu 설정에서 'Server-Side Requests'를 켜야 백그라운드에서도 응답이 끊기지 않아요.",
                          systemImage: "bolt.horizontal.circle")
                    Label("나중에 설정을 열려면 화면을 세 손가락으로 길게 누르세요.",
                          systemImage: "hand.tap")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.pageBackground.ignoresSafeArea())
        .onAppear {
            if address.isEmpty, let last = settings.recentURLs.first { address = last.absoluteString }
        }
    }

    private func connect() {
        guard !isConnecting else { return }
        errorText = nil
        guard let url = ServerAddress.normalize(address) else {
            errorText = "주소를 확인해 주세요."
            return
        }
        isConnecting = true
        Task {
            defer { isConnecting = false }
            do {
                try await settings.makeClient(for: url)?.probe()
                settings.select(url)
            } catch let error as ServerError {
                errorText = error.koreanMessage
            } catch {
                errorText = ServerError.unreachable.koreanMessage
            }
        }
    }
}
