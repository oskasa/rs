import SwiftUI
import UIKit

/// Connect screen until a server is chosen, then the PocketRisu page full screen.
struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var web = WebHost.shared
    @State private var showSettings = false

    var body: some View {
        ZStack {
            if let url = settings.serverURL {
                web.pageColor.ignoresSafeArea()
                WebHostView()
                    .ignoresSafeArea(.keyboard)
                    .onAppear { web.show(url) }
                    .onChange(of: url) { _, newURL in web.show(newURL) }
                overlay
            } else {
                ConnectView()
            }
        }
        .background(ThreeFingerLongPress { showSettings = true })
        .sheet(isPresented: $showSettings) {
            SettingsSheet().environmentObject(settings)
        }
    }

    @ViewBuilder
    private var overlay: some View {
        switch web.phase {
        case .loading where !web.hasLoadedOnce:
            ProgressView("PocketRisu 불러오는 중…")
                .padding(20)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        case .failed(let message):
            VStack(spacing: 14) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
                Text(message)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("주소 바꾸기") { settings.forgetCurrentServer() }
                        .buttonStyle(.bordered)
                    Button("다시 시도") { web.reload() }
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
            }
            .card()
            .padding(24)
            .frame(maxWidth: 480)
        default:
            EmptyView()
        }
    }
}

/// A three-finger long press anywhere opens the app settings.
/// It is attached to the window and never cancels touches, so the page keeps every gesture.
private struct ThreeFingerLongPress: UIViewRepresentable {
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> InstallerView {
        let view = InstallerView()
        view.coordinator = context.coordinator
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: InstallerView, context: Context) {
        context.coordinator.action = action
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }

        @objc func handle(_ recognizer: UILongPressGestureRecognizer) {
            if recognizer.state == .began { action() }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    final class InstallerView: UIView {
        weak var coordinator: Coordinator?
        private weak var installedOn: UIWindow?
        private var recognizer: UILongPressGestureRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, window !== installedOn, let coordinator else { return }
            if let recognizer, let old = installedOn { old.removeGestureRecognizer(recognizer) }
            let press = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handle(_:)))
            press.numberOfTouchesRequired = 3
            press.minimumPressDuration = 0.6
            press.cancelsTouchesInView = false
            press.delaysTouchesBegan = false
            press.delaysTouchesEnded = false
            press.delegate = coordinator
            window.addGestureRecognizer(press)
            recognizer = press
            installedOn = window
        }
    }
}
