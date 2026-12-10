# PocketRisu iOS

노트북에서 돌리는 [PocketRisu](https://github.com/PocketRisu/PocketRisu) 서버에 붙는 아이폰 클라이언트 앱입니다.

- 폰에는 데이터를 두지 않습니다. 노트북 서버 하나가 원본입니다.
- PocketRisu 원본 화면을 그대로 띄우기 때문에 플러그인도 그대로 동작합니다.
- PocketRisu 서버는 수정하지 않습니다.

## 1. 노트북 준비

1. PocketRisu 서버를 평소처럼 실행합니다. 기본 포트는 `6001`입니다.
2. 밖에서도 쓰려면 노트북과 폰에 [Tailscale](https://tailscale.com)을 설치하고 같은 계정으로 로그인합니다. 노트북에서 아래 명령을 실행하면 `https://<노트북 이름>.<tailnet>.ts.net` 주소가 생깁니다.
   ```
   tailscale serve --bg http://localhost:6001
   ```
   같은 와이파이 안에서만 쓸 거라면 `http://<노트북 IP>:6001`로도 접속됩니다.
3. **PocketRisu 설정에서 "Server-Side Requests"를 켜세요.** 이 설정이 꺼져 있으면 폰이 잠들 때 응답 생성이 끊기고 처음부터 다시 시작됩니다. 켜져 있으면 노트북이 끝까지 생성하고, 앱이 응답 도착 알림을 보냅니다.

## 2. 설치

1. GitHub의 **Actions** 탭에서 최신 성공 실행을 열고 `PocketRisu-ipa` artifact를 받습니다. 압축을 풀면 `PocketRisu.ipa`가 나옵니다.
2. [Sideloadly](https://sideloadly.io)나 SideStore, AltStore로 설치합니다.
   - 무료 Apple ID로 설치하면 7일마다 다시 서명해야 합니다. SideStore를 쓰면 폰에서 자동으로 갱신됩니다.

## 3. 사용

- 처음 실행하면 서버 주소를 넣고 **연결**을 누릅니다. 그다음 PocketRisu 화면에서 평소처럼 로그인합니다. 로그인은 한 번만 하면 유지됩니다.
- **세 손가락으로 길게 누르면** 앱 설정이 열립니다. 서버 주소 변경, 새로고침, 응답 알림 설정이 있습니다.
- 응답 도착 알림을 받으려면 앱 설정에 PocketRisu 비밀번호를 한 번 입력합니다. 비밀번호는 폰의 키체인에만 저장됩니다.

## 개발

- `Packages/PocketRisuCore`: 서버 통신과 감시 판단 로직입니다. `swift test`로 테스트합니다.
- `App/`: SwiftUI 앱입니다. `project.yml`(XcodeGen)로 프로젝트를 만듭니다.
- 빌드는 GitHub Actions(`macos-15`)에서 합니다: `.github/workflows/build-ipa.yml`.
- 설계 문서는 `docs/`에 있습니다.

PocketRisu는 GPL-3.0이며, 이 앱은 PocketRisu 코드를 포함하지 않고 그 서버에 접속만 합니다.
