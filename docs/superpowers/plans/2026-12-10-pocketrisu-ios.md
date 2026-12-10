# PocketRisu iOS 클라이언트 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 노트북의 PocketRisu 서버에 붙는 아이폰 클라이언트 앱을 만든다. 원본 웹 화면을 안정적으로 띄우고, 백그라운드에서도 생성 작업을 지켜보다가 끝나면 알림을 보낸다. 서버는 수정하지 않는다.

**Architecture:**
- 서버 통신과 감시 판단 로직은 로컬 Swift 패키지 `PocketRisuCore`에 둔다. 이 부분은 `swift test`로 CI에서 테스트한다.
- 앱 타깃 `PocketRisu`(XcodeGen)는 아래를 담는다:
  - SwiftUI 연결 화면과 설정 시트
  - 앱 수명 동안 하나만 유지하는 `WKWebView`(`WebHost`)
  - 무음 오디오로 앱을 깨워 두는 `BackgroundKeeper`
  - `JobMonitor`(Core의 감시 로직, 알림, 오디오를 연결)

**Tech Stack:** Swift 5.10+, SwiftUI, iOS 17, WebKit, AVFoundation, UserNotifications, Network(`NWPathMonitor`), XcodeGen, GitHub Actions `macos-15`. 외부 의존성은 없다.

**Spec:** `docs/2026-12-10-pocketrisu-ios-design.md` (개정 2와 5.3)

## Global Constraints

- PocketRisu 서버 코드는 수정하지 않는다.
- 네이티브 코드가 호출하는 서버 경로는 다음뿐이다:
  - `GET /api/test_auth`
  - `POST /api/login`
  - `POST /api/token/refresh`
  - `GET /api/model-jobs?active=1`
  - `GET /api/model-jobs/:id`
- 그 외 쓰기 경로(`/api/write`, `/api/patch`, `/api/model-jobs/:id/claim`, `DELETE` 등)는 절대 호출하지 않는다. 작업 claim은 웹 화면의 복구 로직 몫이다.
- 최소 iOS 17.0, iPhone 전용(`TARGETED_DEVICE_FAMILY: "1"`). 표시 이름은 `PocketRisu`, 번들 id는 `app.pocketrisu.ios`, 프로젝트와 스킴 이름도 `PocketRisu`.
- Info.plist:
  - `NSAppTransportSecurity.NSAllowsArbitraryLoads = true`
  - `UIBackgroundModes = [audio]`
  - `NSLocalNetworkUsageDescription = "노트북의 PocketRisu 서버에 연결하기 위해 필요해요."`
  - `UIFileSharingEnabled = true`
  - `UILaunchScreen = {}`
- 사용자에게 보이는 문구는 한국어로 쓴다. 정확한 문구는 이 계획에 적힌 그대로 쓴다.
- 감시 간격은 3초, 감시 최대 시간은 65분(3900초), 토큰 갱신은 받은 뒤 240초가 지나면 한다. 요청 타임아웃은 10초다.
- 테마: 모서리 16pt, 배경은 `Color(.systemGroupedBackground)`, 카드는 `Color(.secondarySystemGroupedBackground)`, 시스템 폰트를 쓴다.
- Mac과 로컬 Swift가 없다. 빌드와 테스트는 모두 GitHub Actions에서 한다. "CI 확인"은 push한 뒤 workflow 결과를 보는 것이다. "기기 확인"은 사용자가 IPA를 설치해서 체크리스트를 확인하는 것이다.

## Review Focus

1. **서버가 꺼졌거나 주소가 틀린 경우:** 연결 화면이 10초 안에 "서버에 연결할 수 없어요. 노트북의 PocketRisu와 Tailscale이 켜져 있는지 확인해 주세요."를 보여 줘야 한다. 멈추면 안 된다. → Task 2 `testUnreachableMapsToUnreachable`.
2. **감시 중에 토큰이 만료되는 경우(5분):** 감시는 생성이 끝날 때까지 계속돼야 한다. 만료 응답이 오면 갱신을 한 번 하고 재시도한다. 갱신이 실패하면 재로그인한다. → Task 2 `testExpiredTokenRefreshesAndRetries`, `testRefreshFailureFallsBackToLogin`.
3. **감시 중에 네트워크가 끊기는 경우(지하철, 와이파이에서 LTE로 전환):** 오류 한 번으로 감시를 끝내면 안 된다. 65분까지 계속 시도해야 한다. → Task 3 `testPollErrorsKeepWatching`.
4. **작업이 사라진 경우(서버 재시작 시 failed 처리, 404):** "실패" 알림을 한 번 보내고 그 작업 감시를 끝내야 한다. → Task 3 `testMissingJobNotifiesFailureOnce`.
5. **같은 작업에 알림이 두 번 가는 경우:** 앱을 몇 번 오가도 작업 하나에는 알림이 한 번만 가야 한다. → Task 3 `testAlreadyNotifiedIsNotRepeated`.

---

## File Structure

```
project.yml                                   (Task 1)
.github/workflows/build-ipa.yml               (Task 1)
README.md                                     설치, Server-Side Requests 켜기, Tailscale 안내 (Task 1, Task 6에서 보강)
Packages/PocketRisuCore/Package.swift         (Task 1)
Packages/PocketRisuCore/Sources/PocketRisuCore/
  ServerAddress.swift      주소 정규화 (Task 1)
  HTTPTransport.swift      전송 프로토콜 + URLSession 구현 (Task 2)
  ServerClient.swift       test_auth, 로그인, 갱신, 작업 조회 (Task 2)
  ModelJob.swift           (Task 2)
  JobWatch.swift           감시 판단 상태 기계 (Task 3)
Packages/PocketRisuCore/Tests/PocketRisuCoreTests/
  ServerAddressTests.swift  ServerClientTests.swift  JobWatchTests.swift  MockTransport.swift
  Fixtures/login.json  model-jobs-active.json  model-job.json  test-auth.json   (Task 2)
App/Sources/App/PocketRisuApp.swift           @main, scenePhase (Task 1, Task 4, Task 6)
App/Sources/App/AppSettings.swift             주소 목록(@AppStorage), Keychain 비밀번호 (Task 4)
App/Sources/Views/Theme.swift                 (Task 4)
App/Sources/Views/ConnectView.swift           첫 실행 연결 화면 (Task 4)
App/Sources/Views/SettingsSheet.swift         세 손가락 길게 누르기로 여는 시트 (Task 4)
App/Sources/Views/RootView.swift              연결 전/후 전환, 오류 덮개 (Task 4, Task 5)
App/Sources/Web/WebHost.swift                 (Task 5)
App/Sources/Web/WebHostView.swift             (Task 5)
App/Sources/Background/BackgroundKeeper.swift 무음 오디오 (Task 6)
App/Sources/Background/JobMonitor.swift       (Task 6)
App/Resources/Assets.xcassets                 (Task 1)
```

---

### Task 1: 저장소 뼈대, 주소 정규화, CI

**Files:**
- Create: `project.yml`, `.github/workflows/build-ipa.yml`, `.gitignore`, `README.md`
- Create: `Packages/PocketRisuCore/Package.swift`, `Sources/PocketRisuCore/ServerAddress.swift`
- Create: `App/Sources/App/PocketRisuApp.swift`(임시로 "PocketRisu" 텍스트만), `App/Resources/Assets.xcassets`(AppIcon 1024 PNG, AccentColor)
- Test: `Tests/PocketRisuCoreTests/ServerAddressTests.swift`

**Interfaces:**
- Produces: `public enum ServerAddress { public static func normalize(_ input: String) -> URL? }`

- [ ] **Step 1: 저장소를 만든다.**
  - 이 폴더에서 `git init -b main`을 실행한다.
  - 사용자가 GitHub에 빈 저장소를 만들고 주소를 알려 준다. `git remote add origin <주소>`로 연결한다.
- [ ] **Step 2: 실패하는 테스트를 쓴다.**

```swift
func testAddsSchemeAndDefaultPort() { XCTAssertEqual(ServerAddress.normalize("192.168.0.5")?.absoluteString, "http://192.168.0.5:6001") }
func testKeepsHttpsWithoutPort() { XCTAssertEqual(ServerAddress.normalize("https://laptop.tail1234.ts.net")?.absoluteString, "https://laptop.tail1234.ts.net") }
func testKeepsExplicitPort() { XCTAssertEqual(ServerAddress.normalize("http://laptop:8080/")?.absoluteString, "http://laptop:8080") }
func testTrimsWhitespace() { XCTAssertEqual(ServerAddress.normalize("  10.0.0.2  ")?.absoluteString, "http://10.0.0.2:6001") }
func testRejectsEmptyAndGarbage() { XCTAssertNil(ServerAddress.normalize("")); XCTAssertNil(ServerAddress.normalize("http://")) }
```

- [ ] **Step 3: `Package.swift`를 쓴다.** tools 5.9, platforms `.iOS(.v17), .macOS(.v14)`, 의존성 없음. 타깃은 `PocketRisuCore`와 `PocketRisuCoreTests`이고, 테스트 타깃은 `resources: [.copy("Fixtures")]`를 갖는다.
- [ ] **Step 4: `normalize`를 구현한다.**
  - 규칙: 앞뒤 공백을 자른다. scheme이 없으면 `http://`를 붙인다. http이고 포트가 없으면 `:6001`을 붙인다. 끝의 `/`와 경로는 버린다. host가 비면 nil이다.
- [ ] **Step 5: `project.yml`을 쓴다.**
  - 타깃 `PocketRisu`, sources는 `App/Sources`와 `App/Resources`, 로컬 패키지 의존성은 `Packages/PocketRisuCore`다.
  - Global Constraints의 Info.plist 키를 `info.properties`로 넣는다.
  - `CODE_SIGNING_ALLOWED: NO`를 둔다.
- [ ] **Step 6: workflow를 쓴다.** `push`와 `workflow_dispatch`에서 실행한다.
  - job `core-tests`(macos-15): `swift test --package-path Packages/PocketRisuCore`.
  - job `ipa`(macos-15, `needs: core-tests`):
    1. 최신 `/Applications/Xcode_16*.app`을 `xcode-select`로 고른다.
    2. `brew install xcodegen`, `xcodegen generate`를 실행한다.
    3. `set -o pipefail`로 `xcodebuild -project PocketRisu.xcodeproj -scheme PocketRisu -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build`를 실행한다. `|| true`는 붙이지 않는다.
    4. `out/Payload/PocketRisu.app`을 zip으로 묶어 `out/PocketRisu.ipa`를 만들고 artifact `PocketRisu-ipa`로 올린다. 실패하면 로그를 artifact로 올린다.
- [ ] **Step 7: `README.md`를 쓴다.** 내용은 설치(Sideloadly나 SideStore, 무료 Apple ID는 7일마다 재서명), 노트북 준비(PocketRisu 실행, Tailscale 권장), 그리고 **"PocketRisu 설정에서 Server-Side Requests를 켜세요"**다.
- [ ] **Step 8: CI를 확인한다.** 기대 결과: core-tests 5개가 통과하고, `PocketRisu-ipa` artifact가 생긴다.
- [ ] **Step 9: 커밋한다.** `chore: scaffold PocketRisu iOS client, core package and IPA workflow`

---

### Task 2: 서버 클라이언트 (읽기 전용)

**Files:**
- Create: `Sources/PocketRisuCore/HTTPTransport.swift`, `ServerClient.swift`, `ModelJob.swift`
- Create: `Tests/PocketRisuCoreTests/MockTransport.swift`, `Fixtures/*.json`
- Test: `Tests/PocketRisuCoreTests/ServerClientTests.swift`

**Interfaces:**
- Consumes: 없음
- Produces:
  - `public protocol HTTPTransport: Sendable { func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) }`
  - `public struct URLSessionTransport: HTTPTransport { public init() }`. ephemeral 설정이고, 요청 타임아웃은 10초, 리소스 타임아웃은 30초다.
  - `public enum ServerError: Error, Equatable { case unreachable, notPocketRisu, wrongPassword, passwordNotSet, http(Int), decoding }`
  - `public struct ModelJob: Decodable, Identifiable, Equatable, Sendable { public let id: String; public let kind: String?; public let status: Status }`
    - `public enum Status: Equatable, Sendable { case running, done, failed, aborted, other(String) }`, 서버 문자열에서 디코딩한다.
    - `var isTerminal: Bool` (`done`, `failed`, `aborted`일 때 true)
  - `public actor ServerClient`
    - `public init(baseURL: URL, password: String?, transport: HTTPTransport, now: @escaping @Sendable () -> Date = Date.init)`
    - `public func probe() async throws`: `GET /api/test_auth` 응답 JSON에 `status` 키가 있으면 성공이다. 없으면 `.notPocketRisu`, 연결 실패는 `.unreachable`이다.
    - `public func verifyPassword() async throws`: 로그인만 한다.
    - `public func activeMainJobs() async throws -> [ModelJob]`: `kind`가 nil이거나 `"main"`인 것만 돌려준다.
    - `public func job(id: String) async throws -> ModelJob?`: 404면 nil이다.

- [ ] **Step 1: 서버 응답 모양을 확인해서 fixture로 남긴다.**
  - PocketRisu main의 `server/node/server.cjs`에서 `/api/test_auth`, `/api/login`, `/api/token/refresh` handler를 읽는다. `server/node/model-jobs.cjs`에서 `GET /api/model-jobs`와 `GET /api/model-jobs/:id`의 응답을 읽는다.
  - 다음을 확인해서 그 모양대로 `Fixtures/*.json`을 만든다:
    - 토큰 필드 이름
    - 목록 응답이 배열인지 `{jobs: [...]}`인지
    - 작업 객체의 id·status·kind 필드 이름과 status 값
    - 오류 응답 본문("Token Expired", "Password not set" 등)
  - 위 Interfaces와 다르면 Interfaces를 실제 모양에 맞추고, 그 차이를 커밋 메시지에 적는다.
- [ ] **Step 2: 실패하는 테스트를 쓴다.** `MockTransport`는 `(method, path)`마다 응답 큐를 갖고, 받은 `URLRequest`를 기록한다.

```swift
func testProbeAcceptsPocketRisu() async throws          // test-auth.json → 성공
func testProbeRejectsOtherServer() async                // 200 "<html>" → .notPocketRisu
func testUnreachableMapsToUnreachable() async           // URLError(.timedOut) / (.cannotConnectToHost) → .unreachable
func testWrongPassword() async                          // login 400/401(fixture 본문) → .wrongPassword
func testPasswordNotSet() async                         // login 400 "Password not set" → .passwordNotSet
func testActiveJobsSendsAuthHeader() async throws       // GET /api/model-jobs?active=1 요청에 risu-auth = fixture 토큰
func testActiveJobsFiltersAuxJobs() async throws        // main 1 + aux 1 → id 1개
func testExpiredTokenRefreshesAndRetries() async throws // 1차 400 "Token Expired" → POST /api/token/refresh → 재시도 200
func testRefreshFailureFallsBackToLogin() async throws  // refresh 400 → POST /api/login → 재시도 200
func testRefreshesProactivelyAfter240s() async throws   // now를 241초 앞으로 → 요청 전에 refresh
func testMissingJobReturnsNil() async throws            // GET /api/model-jobs/x 404 → nil
func testOnlyAllowedPathsAreCalled() async throws       // 모든 테스트의 기록된 경로가 Global Constraints 목록 안에 있음
```

- [ ] **Step 3: CI에서 실패하는지 확인한다.** 기대 결과: "cannot find 'ServerClient' in scope".
- [ ] **Step 4: 구현한다.** 토큰과 발급 시각은 actor 안에 둔다. 만료 응답을 받았을 때 재시도는 요청당 한 번만 한다.
- [ ] **Step 5: CI에서 통과하는지 확인한다.** 기대 결과: ServerClientTests 12개가 통과한다.
- [ ] **Step 6: 커밋한다.** `feat(core): read-only PocketRisu client for auth and model jobs`

---

### Task 3: 감시 판단 로직 (`JobWatch`)

**Files:**
- Create: `Sources/PocketRisuCore/JobWatch.swift`
- Test: `Tests/PocketRisuCoreTests/JobWatchTests.swift`

**Interfaces:**
- Consumes: `ModelJob`
- Produces:
  - `public struct JobWatch: Sendable`. 순수 상태 기계이고, 시간과 결과는 밖에서 넣는다.
    - `public init(tracked: [String], startedAt: Date, alreadyNotified: Set<String>, maxDuration: TimeInterval = 3900)`
    - `public mutating func apply(_ results: [String: Result<ModelJob?, Error>], at: Date) -> [JobWatchEvent]`
    - `public var isFinished: Bool`: 지켜보던 작업이 모두 끝났거나 시간이 다 되면 true다.
    - `public var notifiedIDs: Set<String>`
  - `public enum JobWatchEvent: Equatable, Sendable { case notifyDone(id: String), notifyFailed(id: String), stop(reason: StopReason) }`
  - `public enum StopReason: Equatable, Sendable { case allFinished, timedOut }`

- [ ] **Step 1: 실패하는 테스트를 쓴다.**

```swift
func testDoneJobNotifiesOnceAndStops()          // ["a": .success(done)] → [.notifyDone("a"), .stop(.allFinished)]
func testFailedJobNotifiesFailure()             // failed → [.notifyFailed("a"), .stop(.allFinished)]
func testAbortedJobStopsWithoutNotification()   // aborted → [.stop(.allFinished)]
func testRunningJobKeepsWatching()              // running → [], isFinished == false
func testPollErrorsKeepWatching()               // .failure(URLError) 10번 → [], isFinished == false
func testMissingJobNotifiesFailureOnce()        // .success(nil) → [.notifyFailed("a"), .stop(...)]; 다시 apply해도 추가 알림 없음
func testAlreadyNotifiedIsNotRepeated()         // alreadyNotified ["a"] + done → [.stop(.allFinished)]
func testTwoJobsStopOnlyAfterBoth()             // a done, b running → [.notifyDone("a")]; 다음에 b done → [.notifyDone("b"), .stop(.allFinished)]
func testTimeoutAfter3900s()                    // at = startedAt + 3901, running → [.stop(.timedOut)]
```

- [ ] **Step 2: CI에서 실패하는지 확인한다.**
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: CI에서 통과하는지 확인한다.** 기대 결과: JobWatchTests 9개가 통과한다.
- [ ] **Step 5: 커밋한다.** `feat(core): job watch state machine for background notifications`

---

### Task 4: 연결 화면, 설정 시트, 테마

**Files:**
- Create: `App/Sources/App/AppSettings.swift`, `Views/Theme.swift`, `Views/ConnectView.swift`, `Views/SettingsSheet.swift`, `Views/RootView.swift`
- Modify: `App/Sources/App/PocketRisuApp.swift`

**Interfaces:**
- Consumes: `ServerAddress.normalize`, `ServerClient.probe/verifyPassword`, `ServerError`, `URLSessionTransport`
- Produces:
  - `@MainActor final class AppSettings: ObservableObject`
    - `@Published var serverURL: URL?`: `@AppStorage("server.url")` 기반이다.
    - `@Published var recentURLs: [URL]`: 최대 3개, 최근 것이 앞이다. `"server.recent"`에 JSON으로 저장한다.
    - `var password: String?`: 키체인, service `app.pocketrisu.ios`, account `server.password`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
    - `func select(_ url: URL)`, `func makeClient() -> ServerClient?`
  - `enum Theme { static let radius: CGFloat = 16; static let pageBackground: Color; static let cardBackground: Color }`
  - `func message(for error: ServerError) -> String`. 문구는 다음과 같다:
    - `.unreachable`: "서버에 연결할 수 없어요. 노트북의 PocketRisu와 Tailscale이 켜져 있는지 확인해 주세요."
    - `.notPocketRisu`: "PocketRisu 서버가 아닌 것 같아요. 주소와 포트를 확인해 주세요."
    - `.wrongPassword`: "비밀번호가 맞지 않아요."
    - `.passwordNotSet`: "서버에 비밀번호가 아직 없어요. 먼저 PocketRisu 화면에서 비밀번호를 만들어 주세요."
    - `.http(n)`: "서버 오류 (\(n))"
    - `.decoding`: "서버 응답을 읽지 못했어요."

- [ ] **Step 1: `ConnectView`를 만든다.**
  - 배경은 `Theme.pageBackground`이고, 가운데 카드(`cardBackground`, 모서리 16, 여백 20)를 둔다.
  - 카드 내용: 앱 이름, 주소 TextField(placeholder "예: 192.168.0.5 또는 Tailscale 주소", URL 키보드, 자동 대문자 끔), 최근 주소 버튼들, "연결" 버튼(bordered-prominent, 진행 중에는 ProgressView).
  - 성공하면 `select(url)`을 호출하고, 실패하면 위 문구를 빨간 footnote로 보여 준다.
  - 카드 아래 안내 문구 2줄:
    - "연결한 뒤 PocketRisu 설정에서 'Server-Side Requests'를 켜야 백그라운드에서도 응답이 끊기지 않아요."
    - "나중에 설정을 열려면 화면을 세 손가락으로 길게 누르세요."
- [ ] **Step 2: `SettingsSheet`를 만든다.** `Form`과 `.presentationDetents([.medium, .large])`를 쓴다.
  - **서버:** 현재 주소, "주소 바꾸기"(누르면 ConnectView로 돌아간다), "새로고침".
  - **응답 알림:** 비밀번호 SecureField와 "저장 및 확인" 버튼(`verifyPassword` 결과를 ✅나 오류 문구로 보여 준다). 알림 권한 상태와 "권한 요청" 버튼. 안내 문구: "알림은 PocketRisu의 Server-Side Requests가 켜져 있을 때만 와요. 다른 앱이 소리를 독점하면 그동안 알림이 늦을 수 있어요."
  - **웹 데이터:** "캐시 비우기"(쿠키와 로그인은 유지한다. `WKWebsiteDataStore`에서 디스크·메모리 캐시 타입만 지운다).
  - **정보:** 버전.
- [ ] **Step 3: `RootView`를 만든다.**
  - `serverURL`이 nil이면 ConnectView를, 있으면 웹 화면 자리(이 Task에서는 `Color.black`)를 보여 준다.
  - 전체에 세 손가락 길게 누르기 인식기를 붙이고, 인식되면 SettingsSheet를 연다.
  - 인식기는 `UILongPressGestureRecognizer`(`numberOfTouchesRequired = 3`, `minimumPressDuration = 0.6`, `cancelsTouchesInView = false`)를 윈도우 수준에 붙인다. 웹 화면 터치를 가로채지 않게 하기 위해서다.
- [ ] **Step 4: CI를 확인한다.**
- [ ] **Step 5: 기기 확인 (사용자).**
  - 틀린 주소를 넣으면 10초 안에 안내 문구가 나온다.
  - 맞는 주소를 넣으면 다음 화면으로 넘어가고, 앱을 다시 켜도 그 화면이다.
  - 세 손가락 길게 누르기로 시트가 열린다.
- [ ] **Step 6: 커밋한다.** `feat(app): connect screen, settings sheet and saved servers`

---

### Task 5: 웹 화면 (`WebHost`)

**Files:**
- Create: `App/Sources/Web/WebHost.swift`, `Web/WebHostView.swift`
- Modify: `Views/RootView.swift`, `App/PocketRisuApp.swift`

**Interfaces:**
- Consumes: `AppSettings.serverURL`
- Produces:
  - `@MainActor final class WebHost: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate`
    - `static let shared`
    - `let webView: WKWebView`
    - `@Published private(set) var phase: Phase /* .idle, .loading, .ready, .failed(String) */`
    - `func show(_ url: URL)`: 주소가 같고 페이지가 살아 있으면 아무것도 하지 않는다.
    - `func reload()`
    - `func appBecameActive()`
  - `struct WebHostView: UIViewRepresentable`: `WebHost.shared.webView`를 그대로 쓰고 새로 만들지 않는다.

- [ ] **Step 1: 웹뷰 설정을 쓴다.**
  - `WKWebViewConfiguration`: `websiteDataStore = .default()`, `allowsInlineMediaPlayback = true`, `mediaTypesRequiringUserActionForPlayback = []`.
  - 웹뷰: `allowsBackForwardNavigationGestures = false`, `scrollView.bounces = false`, `scrollView.contentInsetAdjustmentBehavior = .never`, `isInspectable = true`, `underPageBackgroundColor = .black`.
- [ ] **Step 2: 살아남기 처리를 쓴다.**
  - `webViewWebContentProcessDidTerminate`가 오면 `reload()`한다.
  - `appBecameActive()`: `webView.url == nil`이거나 `evaluateJavaScript("1")`이 실패하면 마지막 주소로 다시 불러온다. 그 외에는 아무것도 하지 않는다. 입력 중인 글을 보호하기 위해서다.
  - `NWPathMonitor`를 둔다. `phase == .failed`이고 네트워크가 `.satisfied`로 돌아오면 `reload()`한다.
- [ ] **Step 3: 원본 기능 호환 처리를 쓴다.**
  - `alert`, `confirm`, `prompt`를 `UIAlertController`로 처리한다. 버튼 문구는 "확인"과 "취소"다.
  - `createWebViewWith`(`target=_blank`, `window.open`): 서버와 host가 같으면 현재 웹뷰에서 연다. 다르면 `UIApplication.shared.open`으로 연다.
  - `decidePolicyFor navigationResponse`: `!canShowMIMEType`이거나 `Content-Disposition`에 `attachment`가 있으면 `.download`로 처리한다.
  - `navigationAction.shouldPerformDownload`(a[download], blob 포함)도 `.download`로 처리한다.
  - 다운로드는 `tmp/<suggestedFilename>`에 저장하고, 끝나면 `UIActivityViewController`로 공유한다.
  - 파일 업로드는 기본 동작을 쓴다.
- [ ] **Step 4: RootView를 연결한다.**
  - 웹뷰는 전체 화면으로, `ignoresSafeArea()`를 적용한다.
  - `phase == .loading`이고 처음 로드할 때만 가운데에 ProgressView를 띄운다.
  - `.failed(msg)`면 덮개 카드를 띄운다. 내용은 아이콘 `wifi.exclamationmark`, msg, "다시 시도", "주소 바꾸기"다.
  - scenePhase가 `.active`가 될 때 `appBecameActive()`를 호출한다.
- [ ] **Step 5: CI를 확인한다.**
- [ ] **Step 6: 기기 확인 (사용자). 체크리스트:**
  - (a) 처음 한 번 웹 로그인한 뒤 앱을 완전히 껐다 켜도 로그인 상태다.
  - (b) 플러그인이 평소처럼 동작한다.
  - (c) 다른 앱에 갔다가 돌아와도 입력 중이던 글이 남아 있다.
  - (d) 백업 `.bin` 내보내기를 하면 공유 시트가 나온다.
  - (e) 캐릭터 이미지와 `.charx` 업로드가 된다.
  - (f) 삭제 확인창이 뜬다.
  - (g) 노치와 홈 인디케이터에 화면이 가리지 않는다. 가린다면 원본 CSS 상태를 보고 safe-area 보정을 이 Task 안에서 추가한다.
  - (h) 키보드가 입력창을 가리지 않는다.
  - (i) 노트북 와이파이를 껐다 켜면 덮개가 나왔다가 자동으로 복구된다.
- [ ] **Step 7: 커밋한다.** `feat(app): persistent PocketRisu web view with recovery, dialogs and downloads`

---

### Task 6: 백그라운드 감시와 알림

**Files:**
- Create: `App/Sources/Background/BackgroundKeeper.swift`, `Background/JobMonitor.swift`
- Modify: `App/PocketRisuApp.swift`, `README.md`(알림 설명)

**Interfaces:**
- Consumes: `ServerClient.activeMainJobs/job(id:)`, `JobWatch`, `JobWatchEvent`, `AppSettings.makeClient()`
- Produces:
  - `@MainActor final class BackgroundKeeper`
    - `static let shared`
    - `func start()`: `AVAudioSession.setCategory(.playback, options: [.mixWithOthers])`, `setActive(true)`, 그리고 `AVAudioEngine`에서 무음 PCM 버퍼를 반복 재생한다.
    - `func stop()`
    - `var isRunning: Bool`
    - 처리: `interruptionNotification`이 `.ended`로 오면 다시 시작한다. `mediaServicesWereReset`이 오면 다시 구성한다.
  - `@MainActor final class JobMonitor`
    - `static let shared`
    - `func appDidEnterBackground()`
    - `func appWillEnterForeground()`
    - 알린 id는 `UserDefaults("jobs.notified")`에 최근 200개까지 저장한다.

- [ ] **Step 1: `JobMonitor.appDidEnterBackground()`를 구현한다.**
  1. 다리 역할로 `beginBackgroundTask`를 건다.
  2. 비밀번호가 없으면 끝낸다.
  3. `activeMainJobs()`를 호출한다. 결과가 비었으면 끝낸다.
  4. `BackgroundKeeper.start()`를 호출하고 `JobWatch(tracked: ids, startedAt: now, alreadyNotified:)`를 만든다.
  5. 3초마다 각 id에 `job(id:)`를 호출해서 결과를 `apply`에 넣는다.
  6. 이벤트에 따라 처리한다:
     - `notifyDone`: 제목 "PocketRisu", 본문 "응답이 도착했어요"로 `UNNotificationRequest`(sound `.default`, trigger nil)를 보낸다.
     - `notifyFailed`: 본문 "응답 생성에 실패했어요"로 같은 방식의 알림을 보낸다.
     - `stop`: `BackgroundKeeper.stop()`을 호출하고 반복을 끝낸다.
  7. 오디오가 켜진 뒤에는 background task를 끝낸다.
- [ ] **Step 2: `appWillEnterForeground()`를 구현한다.** 반복을 취소하고 `BackgroundKeeper.stop()`을 호출한다. 그때까지 알린 id는 저장한다.
- [ ] **Step 3: 알림 설정을 쓴다.**
  - 첫 실행에 `UNUserNotificationCenter.requestAuthorization([.alert, .sound, .badge])`를 호출한다.
  - delegate의 `willPresent`에서는 앱이 앞에 있을 때 `[]`를 돌려준다. 이미 화면을 보고 있으니 알림을 띄우지 않는다.
  - 알림을 누르면 앱만 연다. 결과는 웹 화면의 복구 로직이 넣는다.
- [ ] **Step 4: 연결한다.** PocketRisuApp의 scenePhase에서 `.background`면 `appDidEnterBackground`, `.active`면 `appWillEnterForeground`를 호출한다. 이미 감시 중이면 다시 시작하지 않는다.
- [ ] **Step 5: CI를 확인한다.**
- [ ] **Step 6: 기기 확인 (사용자). 전제: PocketRisu에서 Server-Side Requests를 켜고, 앱 설정에 비밀번호를 저장한다.**
  - (a) 긴 응답을 요청하고 바로 홈 화면으로 나간다. 1~5분 뒤 화면 위에 "응답이 도착했어요" 알림이 온다.
  - (b) 알림을 눌러 돌아오면 응답이 채팅에 들어가 있다. 처음부터 다시 생성하지 않는다.
  - (c) (a)를 하는 동안 유튜브 앱으로 영상을 재생해도 유튜브 소리가 끊기지 않고, 알림도 온다. 알림이 안 오면 그 결과를 기록해서 2단계(노트북 알림 도우미) 판단에 쓴다.
  - (d) 진행 중인 생성이 없을 때 앱을 내리면 오디오가 켜지지 않는다. 제어 센터에 재생 표시가 없어야 한다.
  - (e) 생성 중에 노트북 PocketRisu를 끄면 "응답 생성에 실패했어요"가 한 번만 온다.
- [ ] **Step 7: 커밋한다.** `feat(app): background job watching with silent audio and arrival notifications`

---

## Self-Review 결과

- **설계 문서 대응:**
  - 5.1 화면: Task 4와 5.
  - 5.2 웹뷰 안정성: Task 5.
  - 5.3 백그라운드와 알림: Task 2, 3, 6.
  - 5.4 빌드: Task 1.
  - 6번 빌더 확인 사항: safe-area와 키보드는 Task 5 (g)(h), blob 다운로드는 Task 5 Step 3, test_auth 응답은 Task 2 Step 1에서 다룬다.
- **이름 일관성:** `activeMainJobs`, `job(id:)`, `JobWatch.apply`, `JobWatchEvent`, `BackgroundKeeper.start/stop`, `WebHost.appBecameActive`를 모든 Task에서 같은 이름으로 쓴다.
- **범위 밖:** 노트북 알림 도우미(ntfy), 특정 채팅 바로 열기, 앱이 완전히 꺼진 상태의 알림.
