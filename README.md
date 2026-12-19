# AudioDL

URL에서 음원·영상을 내려받아 **FLAC(무손실) · WAV · MP3 · 원본 · MP4**로 저장하는 macOS · Windows 앱입니다.
YouTube, SoundCloud 등 `yt-dlp`가 지원하는 사이트와 직접 파일 링크를 모두 처리합니다.

- macOS: 네이티브 SwiftUI 앱 (Electron/웹 런타임 없음, universal 바이너리)
- Windows: Electron 앱 (yt-dlp·ffmpeg·ffprobe 내장)
- URL 붙여넣기 · 드래그 앤 드롭 · `urls.txt` 드롭으로 일괄 추가
- 항목별 진행률/속도/남은 시간, 동시 다운로드, 취소·재시도
- **MP4 동영상 저장 + 해상도 선택 (최고 화질 / 2160p / 1440p / 1080p / 720p / 480p / 360p)**
- 메타데이터 태그 삽입, 중복 파일 자동 넘버링, 완료 시 알림음
- **로그인/회원 전용 콘텐츠 인증**: 브라우저 쿠키(Chrome · Safari · Firefox · Edge · Brave) 또는 `cookies.txt` 파일
- GUI와 동일한 엔진의 CLI 모드 제공 (macOS · Windows)

## 다운로드

최신 릴리스: <https://github.com/cimematic/audiodl/releases/latest>

| OS | 파일 | 설명 |
|---|---|---|
| macOS 14 Sonoma 이상 (Apple Silicon · Intel) | `AudioDL-macOS-universal.zip` | 압축을 풀어 `AudioDL.app`을 응용 프로그램 폴더로 이동 |
| Windows 10/11 (x64) | `AudioDL-Setup-<버전>.exe` | 설치 마법사 (시작 메뉴·바로 가기 생성) |
| Windows 10/11 (x64) | `AudioDL-Portable-<버전>.exe` | 설치 없이 실행하는 포터블 버전 |

- **Windows** 버전에는 `yt-dlp.exe`, `ffmpeg.exe`, `ffprobe.exe`가 함께 포함되어 별도 설치가 필요 없습니다.
- **macOS** 버전은 `yt-dlp`와 `ffmpeg`가 필요합니다.

```bash
brew install yt-dlp ffmpeg
```

### macOS 첫 실행 안내

macOS 빌드는 ad-hoc 서명만 되어 있어 처음 실행 시 Gatekeeper 경고가 나타날 수 있습니다.
`/Applications`으로 옮긴 뒤 터미널에서 아래를 한 번 실행하세요.

```bash
xattr -dr com.apple.quarantine /Applications/AudioDL.app
```

## macOS 빌드

```bash
git clone https://github.com/cimematic/audiodl.git
cd audiodl
./build.sh
open dist/AudioDL.app
```

빌드 결과물은 `dist/AudioDL.app`이며 `arm64` + `x86_64` universal 바이너리로 ad-hoc 서명됩니다.
아이콘은 `Tools/make_icon.swift`가 `Resources/AppIcon.icns`를 생성합니다(최초 1회).

로컬에 설치할 때는:

```bash
./build.sh
rm -rf /Applications/AudioDL.app
ditto dist/AudioDL.app /Applications/AudioDL.app
xattr -dr com.apple.quarantine /Applications/AudioDL.app
```

## Windows 빌드

Windows용 빌드와 패키징 방법은 [`windows/README.md`](windows/README.md)를 참고하세요.
GitHub Actions(`.github/workflows/build.yml`)가 태그 푸시 시 macOS·Windows 빌드를 만들어 릴리스에 자동 첨부합니다.

## 사용법

1. URL을 입력창에 붙여넣고 **추가**(또는 창으로 드래그).
2. 출력 포맷(FLAC/WAV/MP3/원본/MP4)과 저장 폴더를 확인. MP4 선택 시 해상도를 고릅니다.
3. **다운로드 시작**(macOS: ⌘R).
4. 완료된 항목의 폴더 아이콘으로 Finder/탐색기에서 바로 확인.

`urls.txt` 파일을 창에 끌어다 놓으면 한 줄에 하나씩 일괄 추가됩니다. `#`으로 시작하는 줄은 무시합니다.

### macOS 단축키

| 단축키 | 동작 |
|---|---|
| ⌘R | 다운로드 시작 |
| ⌘. | 모두 중지 |
| ⌘, | 설정 |
| ⇧⌘O | 저장 폴더 열기 |

### 포맷

| 포맷 | 설명 |
|---|---|
| FLAC | 무손실 압축, 기본값. 스트리밍 원본이 손실 압축이어도 추가 손실 없음 |
| WAV | 무압축(PCM 16-bit). 태그/커버 미지원 |
| MP3 | LAME VBR 최고 음질(`-q:a 0`) |
| 원본 | 재인코딩 없이 원본 오디오만 추출 (m4a/webm/opus 등) |
| MP4 | 동영상. H.264/AAC 우선, 해상도 선택 가능. 1440p 이상은 VP9/AV1 코덱이 쓰일 수 있음 |

### 회원 전용 · 로그인 콘텐츠 (인증)

Patreon처럼 로그인·멤버십이 필요한 사이트는 설정 → **인증 (회원 전용 · 로그인 콘텐츠)** 에서 인증 정보를 지정합니다.
**본인 계정으로 접근 권한이 있는 콘텐츠에만 사용하세요.** 결제나 멤버십 권한 자체를 우회하지 않습니다.

| 방법 | 설명 |
|---|---|
| 브라우저 쿠키 | Chrome · Safari · Firefox · Edge · Brave 선택, 필요 시 프로필(예: `Default`, `Profile 1`) 입력 |
| 쿠키 파일 | 브라우저 확장 프로그램 등으로 내보낸 `cookies.txt`(Netscape 형식) 지정. 브라우저 쿠키보다 우선 |

- Chrome/Edge/Brave 쿠키는 브라우저를 종료해야 읽을 수 있으며, macOS에서는 키체인 접근 허용을 묻는 창이 뜰 수 있습니다.
- 서버가 "이 게시물에 접근 권한이 없습니다"라고 응답하면 해당 계정에 그 게시물의 멤버십/로그인 권한이 없는 것이므로 다운로드할 수 없습니다.
- 쿠키는 로그인 인증 정보입니다. 다른 사람과 공유하거나 저장소에 올리지 마세요.

## CLI 모드

### macOS

`~/.local/bin/audiodl` 래퍼가 설치되어 있다면 터미널에서 바로 실행할 수 있습니다. `--cli` 없이 URL만 넘겨도 됩니다.

```bash
audiodl "https://www.youtube.com/watch?v=..." -f flac -o ~/Music/AudioDL
audiodl "https://download.samplelib.com/mp3/sample-3s.mp3" -f mp3
audiodl "https://www.youtube.com/watch?v=..." -f mp4 -r 1080 -o ~/Movies
audiodl "<회원 전용 URL>" -f mp4 -r 1080 --cookies-from-browser chrome
audiodl "<회원 전용 URL>" -f mp4 --cookies ~/Downloads/cookies.txt
audiodl --help
```

### Windows

```powershell
AudioDL.exe --cli "https://www.youtube.com/watch?v=..." -f mp4 -r 1080 -o "$HOME\Videos"
AudioDL.exe --cli "https://download.samplelib.com/mp3/sample-3s.mp3" -f mp3
AudioDL.exe --cli "<회원 전용 URL>" -f mp4 --cookies-from-browser chrome
AudioDL.exe --cli "<회원 전용 URL>" -f mp4 --cookies "%USERPROFILE%\Downloads\cookies.txt"
```

개발 중에는 `npm start -- --cli <URL> ...`로 실행합니다.

### 공통 옵션

- `-f, --format`: `flac` · `wav` · `mp3` · `copy` · `mp4`
- `-r, --resolution`: MP4 해상도 `best` · `2160` · `1440` · `1080` · `720` · `480` · `360` (기본 1080)
- `-o, --out`: 저장 폴더 (기본 `~/Music/AudioDL`, Windows는 `%USERPROFILE%\Music\AudioDL`)
- `--cookies`: `cookies.txt` 파일 경로 (지정 시 브라우저 쿠키보다 우선)
- `--cookies-from-browser`: `chrome`, `chrome:Profile 1`, `safari`, `firefox`, `edge`, `brave`
- 종료 코드: 성공 `0`, 실패 `1`, 잘못된 인자 `2` (macOS)

## 동작 방식

```
URL 추가 → 대기열 → yt-dlp(-x 또는 MP4 병합) → ffmpeg 변환 → 파일명/태그 정리
                       └ 실패 시: 직접 파일 링크면 curl + ffmpeg로 폴백 (오디오)
```

- 동시 다운로드 기본 3개 (설정에서 1~6)
- 인증을 설정하면 yt-dlp에 `--cookies-from-browser <브라우저[:프로필]>` 또는 `--cookies <파일>`을 전달합니다
- 부분 다운로드(`.part`)는 유지되어 다음 시도에서 이어받기 가능
- macOS 설정: `~/Library/Preferences/com.bagjaedu.audiodl.plist`
- Windows 설정: `%APPDATA%\AudioDL\settings.json`
- 기본 저장 위치: `~/Music/AudioDL` (Windows는 `%USERPROFILE%\Music\AudioDL`)

## 제한 사항

- DRM 보호 콘텐츠는 지원하지 않습니다. 서버가 DRM으로 보호해 복호화 키를 주지 않으면 실패합니다.
- 로그인/멤버십 콘텐츠는 **본인 계정에 접근 권한이 있을 때만** 쿠키 인증으로 받을 수 있습니다. 권한 없는 게시물은 다운로드할 수 없습니다.
- 재생목록 전체 다운로드는 현재 단일 항목만 처리합니다.
- 커버 이미지 임베드는 MP3에서만 동작합니다.
- 사이트 변경으로 YouTube 추출이 깨지면 yt-dlp를 업데이트하세요 (`yt-dlp -U`).
- Windows 앱은 코드 서명이 없어 SmartScreen 경고가 나타날 수 있습니다. "추가 정보 → 실행"을 선택하세요.
- `deno` 관련 n-challenge 경고가 나와도 다운로드가 되면 무시해도 됩니다.

## 문제 해결

| 증상 | 해결 |
|---|---|
| 시작 버튼이 동작하지 않음 | 설정에서 yt-dlp/ffmpeg 경로 확인 → **도구 확인** (Windows는 **자동 감지**) |
| `404` / `지원하지 않는 URL` | 링크 만료 또는 비공개 영상 여부 확인 |
| YouTube만 실패 | macOS: `brew upgrade yt-dlp` 후 재시도 / Windows: 최신 릴리스로 업데이트 |
| 파일이 저장되지 않음 | 저장 폴더 쓰기 권한 확인 |
| macOS에서 "손상된 앱" 경고 | `xattr -dr com.apple.quarantine /Applications/AudioDL.app` |
| `이 게시물에 접근 권한이 없습니다` | 해당 게시물에 대한 로그인/멤버십 권한 확인. 권한이 있는 계정의 브라우저로 로그인 후 쿠키 설정 |
| `브라우저 쿠키를 읽지 못했습니다` | 브라우저 종료 후 재시도, macOS는 키체인 허용, 또는 `cookies.txt` 파일 사용 |

## 구조

```
Sources/                 macOS SwiftUI 앱 소스
  AudioDLApp.swift       앱 진입점, 메뉴, CLI/스냅샷/자체 테스트 분기
  Models.swift           포맷/해상도/상태/파일명/도구 탐색
  DownloadTask.swift     yt-dlp·curl·ffmpeg 프로세스 실행과 진행률 파싱
  DownloadManager.swift  대기열, 동시성, 설정 영속화
  ContentView.swift      메인 UI
  DownloadRow.swift      항목 행 UI
  SettingsView.swift     설정 시트
  CLIRunner.swift        CLI 모드
  Snapshotter.swift      `--snapshot` UI 렌더링 (개발용)
  SelfTester.swift       `--selftest` 통합 테스트 (개발용)
Resources/Info.plist     번들 메타데이터 (v1.2.0)
Tools/make_icon.swift    macOS 앱 아이콘 생성
windows/                 Windows Electron 앱 (main.js, preload.js, renderer/, scripts/)
.github/workflows/       CI: macOS universal + Windows 설치/포터블 빌드, 태그 시 릴리스
build.sh                 macOS 빌드 스크립트
```

## 개발용 검증

```bash
# macOS: UI 스냅샷 (샘플 항목으로 렌더링)
./dist/AudioDL.app/Contents/MacOS/AudioDL --snapshot /tmp/audiodl-ui.png

# macOS: 실제 다운로드 2건 + 실패 1건 통합 테스트
./dist/AudioDL.app/Contents/MacOS/AudioDL --selftest /tmp/audiodl-selftest

# Windows 앱 (macOS/Linux에서도 Homebrew 도구로 실행 가능)
cd windows
npm install
npx electron . --snapshot /tmp/audiodl-win-ui.png
npx electron . --selftest /tmp/audiodl-win-selftest
```
