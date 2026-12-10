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
        // Retries through network hand-offs, and once more if the page is still creating the job.
        guard case .jobs(let jobs) = await JobDiscovery.discover(fetch: { try await client.activeMainJobs() }),
              !Task.isCancelled
        else { return }

        BackgroundKeeper.shared.start()
        // Only let go of the background task once the audio really keeps us awake;
        // otherwise keep polling for as long as iOS lets this task run.
        if BackgroundKeeper.shared.isRunning { endBackgroundTask() }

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
                case .stop(reason: .serverUnreachable):
                    await post(id: "server-lost-\(Int(Date().timeIntervalSince1970))",
                               body: "노트북 서버에 연결할 수 없어서 응답 알림을 멈췄어요. 앱을 열면 응답을 이어서 받아요.")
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
        // The expiration handler runs on the main thread and must end the task before it returns,
        // or iOS terminates the app.
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "pocketrisu.jobcheck") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
