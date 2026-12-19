# AudioDL for Windows

macOS 버전과 동일한 기능을 제공하는 Windows용 Electron 앱입니다.

- FLAC · WAV · MP3 · 원본 오디오 · **MP4(해상도 선택: 최고 화질 / 2160p / 1440p / 1080p / 720p / 480p / 360p)**
- URL 붙여넣기 · 드래그 앤 드롭 · `urls.txt` 드롭 일괄 추가
- 항목별 진행률 · 속도 · 남은 시간, 동시 다운로드(1~6), 취소 · 재시도 · 완료 항목 정리
- 저장 폴더 선택, 파일 위치 열기, 메타데이터 태그, MP3 커버 이미지, 완료 알림음
- **로그인/회원 전용 콘텐츠 인증**: 브라우저 쿠키(Chrome · Safari · Firefox · Edge · Brave) 또는 `cookies.txt` 파일
- `yt-dlp.exe` · `ffmpeg.exe` · `ffprobe.exe` 내장 (릴리스 빌드)
- CLI 모드: `AudioDL.exe --cli <URL> [-f flac|wav|mp3|copy|mp4] [-r 1080] [-o 폴더] [--cookies cookies.txt | --cookies-from-browser chrome[:Profile 1]]`

## 다운로드

[GitHub Releases](https://github.com/cimematic/audiodl/releases/latest)에서 받을 수 있습니다.

| 파일 | 설명 |
|---|---|
| `AudioDL-Setup-<버전>.exe` | 설치 마법사 (설치 폴더 선택 가능, 시작 메뉴 바로 가기) |
| `AudioDL-Portable-<버전>.exe` | 설치 없이 실행하는 포터블 버전 |

릴리스 빌드에는 도구가 함께 들어 있어 별도로 설치할 것이 없습니다.
코드 서명이 없어 SmartScreen 경고가 나타날 수 있으며, **추가 정보 → 실행**을 선택하면 됩니다.

## 요구 사항

- Windows 10 / 11 (x64)
- 개발/빌드 시: Node.js 20 이상

## 소스에서 실행

```powershell
cd windows
npm install

# 도구 내장 없이 실행 (PATH 또는 설정의 yt-dlp/ffmpeg 경로 사용)
npm start

# Windows 빌드용 도구 내려받기: yt-dlp.exe, ffmpeg.exe, ffprobe.exe → resources\bin
powershell -ExecutionPolicy Bypass -File scripts\fetch-tools.ps1
```

도구 탐색 순서:

1. 설정에 저장된 경로
2. `AUDIODL_TOOL_DIR` 환경 변수
3. 내장 도구 폴더 (`resources\bin` — 패키징 후에는 설치 폴더의 `resources\bin`)
4. 실행 파일 옆의 `bin` 폴더
5. 시스템 `PATH`

설정의 **자동 감지** 버튼으로 다시 찾을 수 있고, **도구 확인**으로 버전을 확인할 수 있습니다.

## Windows 설치 파일 만들기

```powershell
cd windows
npm install
powershell -ExecutionPolicy Bypass -File scripts\fetch-tools.ps1
npm run dist:win
```

`release\` 폴더에 `AudioDL-Setup-<버전>.exe`와 `AudioDL-Portable-<버전>.exe`가 생성됩니다.

CI에서는 `.github/workflows/build.yml`의 `build-windows` 잡이 같은 과정을 자동으로 수행합니다.

## 회원 전용 · 로그인 콘텐츠 (인증)

Patreon처럼 로그인·멤버십이 필요한 콘텐츠는 설정 → **인증 (회원 전용 · 로그인 콘텐츠)** 에서 지정합니다.
**본인 계정으로 접근 권한이 있는 콘텐츠에만 사용하세요.** 결제나 멤버십 권한 자체를 우회하지 않습니다.

- **브라우저**: Chrome, Safari, Firefox, Edge, Brave 중 선택. Chrome 계열은 브라우저를 종료한 뒤 시도하세요.
- **프로필**: 기본 프로필이 아니면 이름을 입력합니다 (예: `Default`, `Profile 1`).
- **쿠키 파일**: Netscape 형식 `cookies.txt` 경로. 지정하면 브라우저 쿠키보다 우선합니다.
- 서버가 "이 게시물에 접근 권한이 없습니다"라고 응답하면 해당 계정에 그 게시물의 접근 권한이 없는 것입니다.

## 자체 테스트 · UI 스냅샷

```powershell
# 오디오 2건 성공 + 실패 1건, MP4 1080p(H.264/AAC) 1건 검증
npm start -- --selftest C:\temp\audiodl-selftest

# UI 스냅샷 PNG 저장
npm start -- --snapshot C:\temp\audiodl-ui.png

# CLI 모드
npm start -- --cli "https://download.samplelib.com/mp4/sample-5s.mp4" -f mp4 -r 1080 -o C:\temp\audiodl-out
npm start -- --cli "<회원 전용 URL>" -f mp4 --cookies-from-browser chrome
```

패키징된 앱에서는 `AudioDL.exe --selftest <폴더>`, `AudioDL.exe --cli <URL> ...`로 실행합니다.

## 동작 방식

- 메인 프로세스(`main.js`)가 `yt-dlp.exe`를 실행하고 진행률/파일 경로를 파싱해 렌더러에 전달합니다.
- 렌더러(`renderer/`)는 `preload.js`의 `window.audioDL` API만 사용합니다 (`contextIsolation: true`, `nodeIntegration: false`).
- MP4는 `yt-dlp`에 `--merge-output-format mp4 --remux-video mp4`와 해상도 선택자를 전달합니다.
  - 선택자: `bv*[vcodec^=avc1][height<=?H]+ba[acodec^=mp4a]` 우선, 없으면 mp4/m4a → 임의 코덱 → 단일 파일 순으로 폴백
- 취소 시 Windows에서는 `taskkill /T /F`로 yt-dlp·ffmpeg 프로세스 트리를 종료합니다.
- 인증 설정 시 yt-dlp에 `--cookies-from-browser <브라우저[:프로필]>` 또는 `--cookies <파일>`을 전달합니다.
- 설정은 `%APPDATA%\AudioDL\settings.json`에 저장됩니다.

## 폴더 구조

```
windows/
  main.js                 Electron 메인 프로세스: 대기열, yt-dlp 실행, 설정, IPC, CLI/테스트 모드
  preload.js              렌더러에 안전한 API 노출
  renderer/
    index.html            UI 마크업
    styles.css            스타일
    app.js                UI 렌더링 및 이벤트 처리
  scripts/fetch-tools.ps1 Windows 빌드용 yt-dlp/ffmpeg/ffprobe 다운로드
  assets/icon.ico         앱 아이콘
  package.json            electron-builder 설정 (NSIS 설치 + 포터블)
```
