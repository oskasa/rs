import UIKit
import UserNotifications
import PocketRisuCore

/// Watches PocketRisu's server-side generation jobs while the app is in the background
/// and posts a notification when a reply has arrived.
///
/// It only reads job status. Putting the reply into the chat is PocketRisu's own
/// recovery, which runs when the page is visible again.
@MainActor
final class JobMonitor {
    static let shared = JobMonitor()

    static let pollInterval: Duration = .seconds(3)
    private static let notifiedKey = "jobs.notified"

    private var loop: Task<Void, Never>?
    private var generation = 0
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    private init() {}

    func appDidEnterBackground() {
        guard loop == nil else { return }
        guard AppSettings.shared.hasPassword, let client = AppSettings.shared.makeClient() else { return }
        generation += 1
        let myGeneration = generation
        beginBackgroundTask()
        loop = Task { [weak self] in
            await self?.watch(client)
            self?.finish(myGeneration)
        }
    }

    func appWillEnterForeground() {
        generation += 1
        loop?.cancel()
        loop = nil
        BackgroundKeeper.shared.stop()
        endBackgroundTask()
    }

    // MARK: Watching

    private func watch(_ client: ServerClient) async {
        // The page may still be creating the job if the user left right after sending.
        var jobs = (try? await client.activeMainJobs()) ?? []
        if jobs.isEmpty {
            try? await Task.sleep(for: .seconds(2))
            jobs = (try? await client.activeMainJobs()) ?? []
        }
        guard !jobs.isEmpty, !Task.isCancelled else { return }

        BackgroundKeeper.shared.start()
        endBackgroundTask()

        let ids = jobs.map(\.id)
        var watch = JobWatch(tracked: ids, startedAt: Date(), alreadyNotified: loadNotified())
        while !Task.isCancelled && !watch.isFinished {
            try? await Task.sleep(for: Self.pollInterval)
            if Task.isCancelled { break }

            var results: [String: Result<ModelJob?, Error>] = [:]
            for id in ids {
                do { results[id] = .success(try await client.job(id: id)) } catch { results[id] = .failure(error) }
            }
            for event in watch.apply(results, at: Date()) {
                switch event {
                case .notifyDone(let id): await post(id: id, body: "응답이 도착했어요")
                case .notifyFailed(let id): await post(id: id, body: "응답 생성에 실패했어요")
                case .stop: break
                }
            }
            saveNotified(watch.notifiedIDs)
        }
    }

    private func finish(_ finishedGeneration: Int) {
        guard finishedGeneration == generation else { return }
        loop = nil
        BackgroundKeeper.shared.stop()
        endBackgroundTask()
    }

    // MARK: Notifications

    private func post(id: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = "PocketRisu"
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: "job-\(id)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private func loadNotified() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: Self.notifiedKey) ?? [])
    }

    private func saveNotified(_ ids: Set<String>) {
        var list = UserDefaults.standard.stringArray(forKey: Self.notifiedKey) ?? []
        for id in ids where !list.contains(id) { list.append(id) }
        UserDefaults.standard.set(Array(list.suffix(200)), forKey: Self.notifiedKey)
    }

    // MARK: Background task bridge

    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "pocketrisu.jobcheck") { [weak self] in
            Task { @MainActor in self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
