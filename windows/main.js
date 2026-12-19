const { app, BrowserWindow, ipcMain, dialog, shell, clipboard, Menu } = require('electron');
const { spawn, spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');

app.commandLine.appendSwitch('autoplay-policy', 'no-user-gesture-required');

const IS_WIN = process.platform === 'win32';
const EXE = IS_WIN ? '.exe' : '';
const FORMATS = ['flac', 'wav', 'mp3', 'copy', 'mp4'];
const RESOLUTIONS = [0, 2160, 1440, 1080, 720, 480, 360];
const COOKIE_BROWSERS = ['none', 'chrome', 'safari', 'firefox', 'edge', 'brave'];

let mainWindow = null;
let settings = null;
let items = [];
const tasks = new Map();
let broadcastTimer = null;

// ---------------------------------------------------------------- settings

function defaultOutputDir() {
  return path.join(os.homedir(), 'Music', 'AudioDL');
}

function isExecutable(filePath) {
  if (!filePath) return false;
  try {
    const stat = fs.statSync(filePath);
    if (!stat.isFile()) return false;
    fs.accessSync(filePath, fs.constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

function findTool(name) {
  const exe = name + EXE;
  const roots = [
    process.env.AUDIODL_TOOL_DIR,
    process.resourcesPath ? path.join(process.resourcesPath, 'bin') : null,
    path.join(__dirname, 'resources', 'bin')
  ].filter(Boolean);
  const candidates = roots.map((dir) => path.join(dir, exe));
  if (!IS_WIN) {
    candidates.push(`/opt/homebrew/bin/${name}`, `/usr/local/bin/${name}`, `/usr/bin/${name}`);
  }
  if (IS_WIN) {
    candidates.push(path.join(path.dirname(process.execPath), 'bin', exe));
  }
  return candidates.find(isExecutable) || '';
}

function settingsFile() {
  return path.join(app.getPath('userData'), 'settings.json');
}

function loadSettings() {
  let saved = {};
  try {
    saved = JSON.parse(fs.readFileSync(settingsFile(), 'utf8'));
  } catch {
    saved = {};
  }
  const next = {
    format: 'flac',
    videoHeight: 1080,
    outputDir: defaultOutputDir(),
    embedMetadata: true,
    embedThumbnail: false,
    playSound: true,
    maxConcurrent: 3,
    ytdlpPath: '',
    ffmpegPath: '',
    cookieBrowser: 'none',
    cookieProfile: '',
    cookiesFile: '',
    ...saved
  };
  if (!FORMATS.includes(next.format)) next.format = 'flac';
  if (!RESOLUTIONS.includes(Number(next.videoHeight))) next.videoHeight = 1080;
  next.videoHeight = Number(next.videoHeight);
  next.maxConcurrent = Math.min(6, Math.max(1, Number(next.maxConcurrent) || 3));
  if (!isExecutable(next.ytdlpPath)) next.ytdlpPath = findTool('yt-dlp');
  if (!isExecutable(next.ffmpegPath)) next.ffmpegPath = findTool('ffmpeg');
  if (typeof next.outputDir !== 'string' || !next.outputDir) next.outputDir = defaultOutputDir();
  if (!COOKIE_BROWSERS.includes(next.cookieBrowser)) next.cookieBrowser = 'none';
  next.cookieProfile = typeof next.cookieProfile === 'string' ? next.cookieProfile.trim() : '';
  next.cookiesFile = typeof next.cookiesFile === 'string' ? next.cookiesFile.trim() : '';
  settings = next;
  return next;
}

function persistSettings() {
  try {
    fs.mkdirSync(app.getPath('userData'), { recursive: true });
    fs.writeFileSync(settingsFile(), JSON.stringify(settings, null, 2));
  } catch {
    // ignore persistence errors
  }
}

// ------------------------------------------------------------------- state

function toolsAvailable() {
  return isExecutable(settings.ytdlpPath) && isExecutable(settings.ffmpegPath);
}

function displayName(urlString) {
  try {
    const url = new URL(urlString);
    const last = decodeURIComponent(url.pathname.split('/').filter(Boolean).pop() || '');
    return (last && last !== '/') ? last : (url.host || urlString);
  } catch {
    return urlString;
  }
}

function derivedState() {
  const count = (status) => items.filter((item) => item.status === status).length;
  const running = count('running');
  const queued = count('queued');
  const done = count('done');
  const failed = count('failed');
  const parts = [];
  if (running) parts.push(`진행 ${running}`);
  if (queued) parts.push(`대기 ${queued}`);
  if (done) parts.push(`완료 ${done}`);
  if (failed) parts.push(`실패 ${failed}`);
  return {
    isRunning: running > 0 || queued > 0,
    canStart: items.some((item) => item.status === 'queued' || item.status === 'failed'),
    hasFinishedItems: items.some((item) => ['done', 'failed', 'cancelled'].includes(item.status)),
    summary: parts.join(' · '),
    toolsAvailable: toolsAvailable()
  };
}

function statePayload() {
  return { items, settings, derived: derivedState(), platform: process.platform, version: app.getVersion() };
}

function sendStateNow() {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('state', statePayload());
  }
}

function broadcast() {
  if (broadcastTimer) return;
  broadcastTimer = setTimeout(() => {
    broadcastTimer = null;
    sendStateNow();
  }, 70);
}

// --------------------------------------------------------------- download

function expandedCookiesFile() {
  const raw = (settings.cookiesFile || '').trim();
  if (!raw) return '';
  if (raw === '~') return os.homedir();
  if (raw.startsWith('~/') || raw.startsWith('~\\')) return path.join(os.homedir(), raw.slice(1));
  return raw;
}

function cookieBrowserSpec() {
  if (!settings.cookieBrowser || settings.cookieBrowser === 'none') return '';
  const profile = (settings.cookieProfile || '').trim();
  return profile ? `${settings.cookieBrowser}:${profile}` : settings.cookieBrowser;
}

function cookieFileError() {
  const file = expandedCookiesFile();
  if (!file) return '';
  try {
    if (!fs.statSync(file).isFile()) return `쿠키 파일을 찾을 수 없습니다: ${file}`;
    fs.accessSync(file, fs.constants.R_OK);
    return '';
  } catch {
    return `쿠키 파일을 찾을 수 없습니다: ${file}`;
  }
}

function videoFormatSelector(height) {
  const limit = height > 0 ? `[height<=?${height}]` : '';
  return [
    `bv*[vcodec^=avc1]${limit}+ba[acodec^=mp4a]`,
    `bv*[ext=mp4]${limit}+ba[ext=m4a]`,
    `bv*${limit}+ba`,
    `b${limit}`,
    'b'
  ].join('/');
}

function buildArgs(item) {
  const args = [
    '--ignore-config',
    '--newline',
    '--no-colors',
    '--no-playlist',
    '--retries', '3',
    '--fragment-retries', '3',
    '--socket-timeout', '30',
    '--progress',
    '--progress-template', 'download:PROG|%(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s',
    '--print', 'TITLE|%(title)s',
    '--print', 'after_move:FILE|%(filepath)s',
    '-o', path.join(settings.outputDir, '%(title).150s.%(ext)s')
  ];

  if (item.format === 'mp4') {
    args.push(
      '-f', videoFormatSelector(item.videoHeight),
      '--merge-output-format', 'mp4',
      '--remux-video', 'mp4'
    );
    if (settings.embedMetadata) args.push('--embed-metadata');
  } else {
    args.push('-x', '--audio-format', item.format === 'copy' ? 'best' : item.format);
    if (settings.embedMetadata && ['flac', 'mp3'].includes(item.format)) args.push('--embed-metadata');
    if (settings.embedThumbnail && item.format === 'mp3') args.push('--embed-thumbnail');
    if (item.format === 'mp3') args.push('--audio-quality', '0');
  }
  const cookieFile = expandedCookiesFile();
  if (cookieFile) {
    args.push('--cookies', cookieFile);
  } else {
    const browserSpec = cookieBrowserSpec();
    if (browserSpec) args.push('--cookies-from-browser', browserSpec);
  }
  args.push(item.url);
  return args;
}

function toolEnvironment() {
  const env = { ...process.env };
  const dirs = [path.dirname(settings.ffmpegPath), path.dirname(settings.ytdlpPath)];
  env.PATH = dirs.join(path.delimiter) + path.delimiter + (env.PATH || env.Path || '');
  env.PYTHONIOENCODING = 'utf-8';
  return env;
}

function stripAnsi(value) {
  return String(value).replace(/\x1b\[[0-9;]*[A-Za-z]/g, '');
}

function cleanMetric(value) {
  const trimmed = String(value || '').trim();
  if (!trimmed || trimmed === 'N/A' || /unknown/i.test(trimmed)) return '';
  return trimmed;
}

function friendlyError(lines, code) {
  const joined = lines.join('\n');
  const lower = joined.toLowerCase();
  if (joined.includes('Unsupported URL')) return '지원하지 않는 URL입니다.';
  if (joined.includes('HTTP Error 404')) return '404: 파일을 찾을 수 없습니다.';
  if (joined.includes('HTTP Error 403')) return '403: 접근이 거부되었습니다.';
  if (lower.includes('you do not have access')) {
    return '이 게시물에 접근 권한이 없습니다. 로그인 또는 멤버십(후원) 권한이 필요합니다.';
  }
  if (lower.includes('failed to decrypt') || lower.includes('failed to extract') ||
      (lower.includes('could not find') && lower.includes('cookie')) ||
      lower.includes('keychain') || lower.includes('cookie database')) {
    return '브라우저 쿠키를 읽지 못했습니다. 브라우저를 종료한 뒤 다시 시도하거나 쿠키 파일(cookies.txt)을 사용하세요.';
  }
  if (joined.includes('Private video') || joined.includes('members-only')) return '비공개 또는 멤버 전용 영상입니다.';
  if (joined.includes('Sign in to confirm') || lower.includes('login required') || lower.includes('sign in') || lower.includes('cookies')) {
    return '로그인이 필요한 콘텐츠입니다. 설정 → 인증에서 브라우저 쿠키나 쿠키 파일을 지정하세요.';
  }
  if (joined.includes('ffmpeg not found') || joined.includes('ffprobe')) return 'ffmpeg를 찾을 수 없습니다. 설정에서 경로를 확인하세요.';
  if (joined.includes('Requested format is not available')) return '사용 가능한 오디오/영상 형식이 없습니다.';
  if (joined.includes('Video unavailable') || joined.includes('This video is unavailable')) return '사용할 수 없는 영상입니다.';
  const last = [...lines].reverse().find((line) => line.includes('ERROR:')) || lines[lines.length - 1];
  if (last) {
    const cleaned = last.replace('ERROR: ', '');
    return cleaned.length > 240 ? `${cleaned.slice(0, 240)}…` : cleaned;
  }
  return `다운로드에 실패했습니다. (종료 코드 ${code})`;
}

function killChild(child) {
  if (!child || child.killed) return;
  if (IS_WIN) {
    spawn('taskkill', ['/pid', String(child.pid), '/T', '/F'], { windowsHide: true });
  } else {
    try { child.kill('SIGTERM'); } catch { /* ignore */ }
  }
}

function pump() {
  let slots = settings.maxConcurrent - items.filter((item) => item.status === 'running').length;
  for (const item of items) {
    if (slots <= 0) break;
    if (item.status === 'queued' && !tasks.has(item.id)) {
      startItem(item);
      slots -= 1;
    }
  }
}

function startItem(item) {
  if (!isExecutable(settings.ytdlpPath) || !isExecutable(settings.ffmpegPath)) {
    item.status = 'failed';
    item.detail = 'yt-dlp 또는 ffmpeg를 찾을 수 없습니다. 설정에서 경로를 확인하세요.';
    broadcast();
    return;
  }
  const cookieProblem = cookieFileError();
  if (cookieProblem) {
    item.status = 'failed';
    item.detail = cookieProblem;
    broadcast();
    return;
  }
  try {
    fs.mkdirSync(settings.outputDir, { recursive: true });
  } catch {
    // handled by tool failure below
  }

  item.status = 'running';
  item.progress = 0;
  item.speed = '';
  item.eta = '';
  item.detail = '다운로드 준비 중';
  item.outputPath = null;
  item.format = settings.format;
  item.videoHeight = settings.format === 'mp4' ? settings.videoHeight : 0;
  item.startedAt = Date.now();
  item.finishedAt = null;

  const task = {
    child: null,
    cancelled: false,
    buffers: { out: '', err: '' },
    errorLines: [],
    lastFilePath: null,
    existingPath: null,
    destinationPath: null,
    finished: false
  };
  tasks.set(item.id, task);
  broadcast();

  let child;
  try {
    child = spawn(settings.ytdlpPath, buildArgs(item), {
      windowsHide: true,
      env: toolEnvironment(),
      stdio: ['ignore', 'pipe', 'pipe']
    });
  } catch (error) {
    task.errorLines.push(`ERROR: ${error.message}`);
    finishTask(item, task, -1);
    return;
  }
  task.child = child;

  const feed = (chunk, isErr) => {
    const key = isErr ? 'err' : 'out';
    let buffer = task.buffers[key] + chunk.toString('utf8');
    const lines = buffer.split(/[\r\n]/);
    buffer = lines.pop() || '';
    task.buffers[key] = buffer;
    for (const line of lines) {
      if (line) handleLine(item, task, line, isErr);
    }
  };

  child.stdout.on('data', (chunk) => feed(chunk, false));
  child.stderr.on('data', (chunk) => feed(chunk, true));
  child.on('error', (error) => {
    task.errorLines.push(`ERROR: 프로세스 실행 실패: ${error.message}`);
    finishTask(item, task, -1);
  });
  child.on('close', (code) => {
    for (const isErr of [false, true]) {
      const rest = task.buffers[isErr ? 'err' : 'out'];
      if (rest) handleLine(item, task, rest, isErr);
    }
    finishTask(item, task, code == null ? -1 : code);
  });
}

function handleLine(item, task, rawLine, isErr) {
  const line = stripAnsi(rawLine).trim();
  if (!line) return;

  if (line.startsWith('PROG|')) {
    if (item.detail !== '다운로드 중') item.detail = '다운로드 중';
    const parts = line.split('|').map((part) => part.trim());
    if (parts.length >= 4) {
      const percent = parseFloat(parts[1].replace('%', ''));
      item.progress = Number.isFinite(percent) ? Math.min(Math.max(percent / 100, 0), 1) : 0;
      const speed = cleanMetric(parts[2]);
      const eta = cleanMetric(parts[3]);
      if (speed) item.speed = speed;
      if (eta) item.eta = eta;
    }
    broadcast();
  } else if (line.startsWith('TITLE|')) {
    const title = line.slice('TITLE|'.length).trim();
    if (title && title !== 'NA') item.title = title;
    broadcast();
  } else if (line.startsWith('FILE|')) {
    task.lastFilePath = line.slice('FILE|'.length).trim();
  } else if (line.includes('[download] Destination: ')) {
    task.destinationPath = line.split('[download] Destination: ').pop().trim();
    item.detail = '다운로드 중';
    broadcast();
  } else if (line.includes('has already been downloaded')) {
    let existing = line.split(' has already been downloaded')[0].replace('[download] ', '');
    task.existingPath = existing.trim();
  } else if (line.includes('[ExtractAudio] Destination: ')) {
    task.lastFilePath = line.split('[ExtractAudio] Destination: ').pop().trim();
    item.detail = '변환 중';
    broadcast();
  } else if (line.includes('[Merger]')) {
    item.detail = '병합 중';
    broadcast();
  } else if (line.includes('[Metadata]') || line.includes('[EmbedThumbnail]') || line.includes('[Fixup')) {
    item.detail = '후처리 중';
    broadcast();
  } else if (isErr && line.includes('ERROR:')) {
    task.errorLines.push(line);
  }
}

function finishTask(item, task, code) {
  if (task.finished) return;
  task.finished = true;
  tasks.delete(item.id);

  const itemExists = items.some((entry) => entry.id === item.id);
  if (!itemExists) {
    pump();
    broadcast();
    return;
  }

  item.finishedAt = Date.now();
  item.speed = '';
  item.eta = '';

  if (task.cancelled || item.status === 'cancelled') {
    item.status = 'cancelled';
    item.progress = 0;
    item.detail = null;
  } else if (code === 0) {
    item.status = 'done';
    item.progress = 1;
    item.detail = null;
    item.outputPath = task.lastFilePath || task.existingPath || task.destinationPath || null;
  } else {
    item.status = 'failed';
    item.progress = 0;
    item.detail = friendlyError(task.errorLines, code);
  }
  broadcast();
  pump();
}

function addItemObject(url) {
  items.push({
    id: crypto.randomUUID(),
    url,
    title: displayName(url),
    status: 'queued',
    progress: 0,
    speed: '',
    eta: '',
    detail: null,
    outputPath: null,
    format: settings.format,
    videoHeight: settings.format === 'mp4' ? settings.videoHeight : 0,
    startedAt: null,
    finishedAt: null
  });
}

function addItems(text) {
  const tokens = [];
  for (const rawLine of String(text || '').split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#')) continue;
    for (const token of line.split(/\s+/)) {
      if (token) tokens.push(token);
    }
  }
  let added = 0;
  let duplicate = 0;
  let invalid = 0;
  for (const token of tokens) {
    let parsed;
    try {
      parsed = new URL(token);
    } catch {
      invalid += 1;
      continue;
    }
    if (!/^https?:$/.test(parsed.protocol) || !parsed.host) {
      invalid += 1;
      continue;
    }
    if (items.some((item) => item.url === token)) {
      duplicate += 1;
      continue;
    }
    addItemObject(token);
    added += 1;
  }
  broadcast();
  return { added, duplicate, invalid };
}

function startAll() {
  if (!toolsAvailable()) {
    return { ok: false, error: 'tools' };
  }
  let pending = 0;
  for (const item of items) {
    if (item.status === 'failed') {
      item.status = 'queued';
      item.progress = 0;
      item.speed = '';
      item.eta = '';
      item.detail = '다운로드 준비 중';
      item.outputPath = null;
      item.finishedAt = null;
      pending += 1;
    } else if (item.status === 'queued') {
      pending += 1;
    }
  }
  if (pending === 0) return { ok: false, error: 'empty' };
  pump();
  broadcast();
  return { ok: true };
}

function cancelItem(item) {
  if (['done', 'failed', 'cancelled'].includes(item.status)) return;
  item.status = 'cancelled';
  item.progress = 0;
  item.detail = null;
  item.speed = '';
  item.eta = '';
  const task = tasks.get(item.id);
  if (task) {
    task.cancelled = true;
    killChild(task.child);
  }
  broadcast();
  pump();
}

function stopAll() {
  let stopped = 0;
  for (const item of items) {
    if (item.status === 'running' || item.status === 'queued') {
      item.status = 'cancelled';
      item.progress = 0;
      item.detail = null;
      item.speed = '';
      item.eta = '';
      stopped += 1;
      const task = tasks.get(item.id);
      if (task) {
        task.cancelled = true;
        killChild(task.child);
      }
    }
  }
  broadcast();
  return { stopped };
}

function filterSettings(patch) {
  const next = {};
  if (patch.format !== undefined && FORMATS.includes(patch.format)) next.format = patch.format;
  if (patch.videoHeight !== undefined && RESOLUTIONS.includes(Number(patch.videoHeight))) {
    next.videoHeight = Number(patch.videoHeight);
  }
  if (patch.embedMetadata !== undefined) next.embedMetadata = Boolean(patch.embedMetadata);
  if (patch.embedThumbnail !== undefined) next.embedThumbnail = Boolean(patch.embedThumbnail);
  if (patch.playSound !== undefined) next.playSound = Boolean(patch.playSound);
  if (patch.maxConcurrent !== undefined) {
    next.maxConcurrent = Math.min(6, Math.max(1, Number(patch.maxConcurrent) || 3));
  }
  if (typeof patch.outputDir === 'string' && patch.outputDir) next.outputDir = patch.outputDir;
  if (typeof patch.ytdlpPath === 'string') next.ytdlpPath = patch.ytdlpPath;
  if (typeof patch.ffmpegPath === 'string') next.ffmpegPath = patch.ffmpegPath;
  if (patch.cookieBrowser !== undefined && COOKIE_BROWSERS.includes(patch.cookieBrowser)) {
    next.cookieBrowser = patch.cookieBrowser;
  }
  if (typeof patch.cookieProfile === 'string') next.cookieProfile = patch.cookieProfile.trim();
  if (typeof patch.cookiesFile === 'string') next.cookiesFile = patch.cookiesFile.trim();
  return next;
}

function applySettings(patch) {
  Object.assign(settings, filterSettings(patch));
  // Reflect the new format/resolution on items that have not started yet.
  for (const item of items) {
    if (!tasks.has(item.id) && ['queued', 'failed', 'cancelled'].includes(item.status)) {
      item.format = settings.format;
      item.videoHeight = settings.format === 'mp4' ? settings.videoHeight : 0;
    }
  }
  persistSettings();
  broadcast();
}

function toolVersion(toolPath) {
  if (!isExecutable(toolPath)) return null;
  try {
    const isFfmpeg = path.basename(toolPath).toLowerCase().startsWith('ffmpeg');
    const result = spawnSync(toolPath, [isFfmpeg ? '-version' : '--version'], {
      windowsHide: true,
      timeout: 6000,
      encoding: 'utf8'
    });
    if (result.status !== 0) return null;
    const output = String(result.stdout || '').trim() || String(result.stderr || '').trim();
    const firstLine = output.split(/\r?\n/)[0].trim();
    if (!firstLine) return null;
    const ffmpegMatch = firstLine.match(/^ffmpeg version (\S+)/);
    if (ffmpegMatch) return ffmpegMatch[1];
    return firstLine.slice(0, 40);
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------- IPC

function registerIpc() {
  ipcMain.handle('state:get', () => statePayload());

  ipcMain.handle('items:add', (_event, text) => addItems(text));

  ipcMain.handle('items:start', () => startAll());

  ipcMain.handle('items:stopAll', () => stopAll());

  ipcMain.handle('items:cancel', (_event, id) => {
    const item = items.find((entry) => entry.id === id);
    if (item) cancelItem(item);
    return { ok: true };
  });

  ipcMain.handle('items:retry', (_event, id) => {
    const item = items.find((entry) => entry.id === id);
    if (!item || ['running', 'queued'].includes(item.status)) return { ok: false };
    if (!toolsAvailable()) return { ok: false, error: 'tools' };
    item.status = 'queued';
    item.progress = 0;
    item.speed = '';
    item.eta = '';
    item.detail = '다운로드 준비 중';
    item.outputPath = null;
    item.finishedAt = null;
    pump();
    broadcast();
    return { ok: true };
  });

  ipcMain.handle('items:remove', (_event, id) => {
    const item = items.find((entry) => entry.id === id);
    if (item && (item.status === 'running' || item.status === 'queued')) {
      const task = tasks.get(item.id);
      if (task) {
        task.cancelled = true;
        killChild(task.child);
      }
    }
    items = items.filter((entry) => entry.id !== id);
    broadcast();
    pump();
    return { ok: true };
  });

  ipcMain.handle('items:clearFinished', () => {
    if (items.some((item) => item.status === 'running' || item.status === 'queued')) {
      return { ok: false, error: 'busy' };
    }
    items = items.filter((item) => !['done', 'failed', 'cancelled'].includes(item.status));
    broadcast();
    return { ok: true };
  });

  ipcMain.handle('output:choose', async () => {
    const result = await dialog.showOpenDialog(mainWindow, {
      title: '저장 폴더 선택',
      defaultPath: settings.outputDir,
      properties: ['openDirectory', 'createDirectory']
    });
    if (result.canceled || !result.filePaths.length) return { ok: false };
    try {
      fs.mkdirSync(result.filePaths[0], { recursive: true });
    } catch {
      // ignore
    }
    applySettings({ outputDir: result.filePaths[0] });
    return { ok: true };
  });

  ipcMain.handle('output:open', async () => {
    try {
      fs.mkdirSync(settings.outputDir, { recursive: true });
    } catch {
      // ignore
    }
    await shell.openPath(settings.outputDir);
    return { ok: true };
  });

  ipcMain.handle('output:reveal', async (_event, filePath) => {
    if (filePath && fs.existsSync(filePath)) {
      shell.showItemInFolder(filePath);
    } else {
      await shell.openPath(settings.outputDir);
    }
    return { ok: true };
  });

  ipcMain.handle('settings:save', (_event, patch) => {
    applySettings(patch || {});
    return statePayload();
  });

  ipcMain.handle('settings:autoTools', () => {
    applySettings({ ytdlpPath: findTool('yt-dlp'), ffmpegPath: findTool('ffmpeg') });
    return statePayload();
  });

  ipcMain.handle('tools:check', () => ({
    ytdlp: toolVersion(settings.ytdlpPath),
    ffmpeg: toolVersion(settings.ffmpegPath)
  }));

  ipcMain.handle('cookies:choose', async () => {
    const result = await dialog.showOpenDialog(mainWindow, {
      title: '쿠키 파일 선택 (cookies.txt)',
      defaultPath: expandedCookiesFile() || os.homedir(),
      properties: ['openFile'],
      filters: [
        { name: '쿠키 텍스트 파일', extensions: ['txt'] },
        { name: '모든 파일', extensions: ['*'] }
      ]
    });
    if (result.canceled || !result.filePaths.length) return statePayload();
    applySettings({ cookiesFile: result.filePaths[0] });
    return statePayload();
  });

  ipcMain.handle('clipboard:read', () => clipboard.readText());

  ipcMain.handle('app:info', () => ({
    version: app.getVersion(),
    platform: process.platform,
    toolsAvailable: toolsAvailable()
  }));
}

// ---------------------------------------------------------------- window

function createWindow(options = {}) {
  const snapshot = Boolean(options.snapshot);
  mainWindow = new BrowserWindow({
    width: 980,
    height: 760,
    minWidth: 880,
    minHeight: 620,
    show: false,
    backgroundColor: '#f3f6fb',
    title: 'AudioDL',
    icon: path.join(__dirname, 'assets', 'icon.ico'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false
    }
  });

  Menu.setApplicationMenu(null);
  mainWindow.setMenuBarVisibility(false);
  mainWindow.loadFile(path.join(__dirname, 'renderer', 'index.html'));

  mainWindow.once('ready-to-show', () => {
    if (!snapshot) mainWindow.show();
  });
  mainWindow.on('closed', () => {
    mainWindow = null;
  });

  if (snapshot) {
    mainWindow.webContents.once('did-finish-load', () => {
      setTimeout(async () => {
        try {
          sendStateNow();
          await new Promise((resolve) => setTimeout(resolve, 900));
          if (process.argv.includes('--settings')) {
            await mainWindow.webContents.executeJavaScript("document.getElementById('settingsBtn').click()");
            await new Promise((resolve) => setTimeout(resolve, 700));
          }
          const image = await mainWindow.webContents.capturePage();
          fs.writeFileSync(options.snapshot, image.toPNG());
          console.log(`스냅샷 저장: ${options.snapshot}`);
          app.exit(0);
        } catch (error) {
          console.error('스냅샷 실패:', error);
          app.exit(1);
        }
      }, 300);
    });
  }
}

// ------------------------------------------------------------- dev modes

function loadSnapshotState() {
  items = [
    {
      id: crypto.randomUUID(), url: 'https://www.youtube.com/watch?v=sample-audio',
      title: '샘플 음원 — 진행 중', status: 'running', progress: 0.42,
      speed: '2.1MiB/s', eta: '00:12', detail: '다운로드 중', outputPath: null,
      format: 'flac', videoHeight: 0
    },
    {
      id: crypto.randomUUID(), url: 'https://www.youtube.com/watch?v=sample-video',
      title: '영상 샘플', status: 'queued', progress: 0, speed: '', eta: '',
      detail: '대기 중', outputPath: null, format: 'mp4', videoHeight: 1080
    },
    {
      id: crypto.randomUUID(), url: 'https://download.samplelib.com/mp3/sample-3s.mp3',
      title: 'sample-3s', status: 'done', progress: 1, speed: '', eta: '',
      detail: null, outputPath: path.join(os.homedir(), 'Music', 'AudioDL', 'sample-3s.flac'),
      format: 'flac', videoHeight: 0
    },
    {
      id: crypto.randomUUID(), url: 'https://example.com/broken-link',
      title: 'broken-link', status: 'failed', progress: 0, speed: '', eta: '',
      detail: '404: 파일을 찾을 수 없습니다.', outputPath: null, format: 'flac', videoHeight: 0
    }
  ];
  settings.format = 'mp4';
  settings.videoHeight = 1080;
  settings.cookieBrowser = 'chrome';
  settings.cookieProfile = 'Default';
  settings.cookiesFile = '';
}

function waitForSettle(timeoutMs) {
  return new Promise((resolve) => {
    const deadline = Date.now() + timeoutMs;
    const timer = setInterval(() => {
      const settled = items.length > 0 && items.every((item) => ['done', 'failed', 'cancelled'].includes(item.status));
      if (settled || Date.now() >= deadline) {
        clearInterval(timer);
        resolve(settled);
      }
    }, 250);
  });
}

function logItems() {
  let failures = 0;
  let successes = 0;
  for (const item of items) {
    const label = { queued: '대기', running: '진행', done: '완료', failed: '실패', cancelled: '취소' }[item.status] || item.status;
    console.log(`[${label}] ${item.title} :: ${item.outputPath || item.detail || ''}`);
    if (item.status === 'done') successes += 1;
    else failures += 1;
  }
  return { successes, failures };
}

function probeMedia(filePath) {
  const ffprobePath = path.join(path.dirname(settings.ffmpegPath), 'ffprobe' + EXE);
  if (!filePath || !fs.existsSync(ffprobePath)) return null;
  const result = spawnSync(ffprobePath, [
    '-v', 'error',
    '-show_entries', 'stream=codec_type,codec_name,height',
    '-of', 'json',
    filePath
  ], { encoding: 'utf8', timeout: 15000, windowsHide: true });
  if (result.status !== 0) return null;
  try {
    return JSON.parse(result.stdout).streams || [];
  } catch {
    return null;
  }
}

async function runSelfTest() {
  app.setPath('userData', path.join(os.tmpdir(), `audiodl-selftest-${Date.now()}`));
  loadSettings();
  const argIndex = process.argv.findIndex((arg) => arg === '--selftest' || arg.startsWith('--selftest='));
  let dir = '';
  const raw = process.argv[argIndex];
  if (raw && raw.startsWith('--selftest=')) {
    dir = raw.slice('--selftest='.length);
  } else if (process.argv[argIndex + 1]) {
    dir = process.argv[argIndex + 1];
  }
  if (!dir) dir = path.join(os.tmpdir(), 'audiodl-selftest-out');
  fs.mkdirSync(dir, { recursive: true });
  settings.outputDir = dir;
  settings.format = 'flac';
  settings.embedMetadata = true;

  console.log(`도구: yt-dlp=${settings.ytdlpPath}, ffmpeg=${settings.ffmpegPath}`);

  // Round 1: audio (2 success + 1 failure detection)
  const audioResult = addItems([
    'https://download.samplelib.com/mp3/sample-3s.mp3',
    'https://download.samplelib.com/mp3/sample-6s.mp3',
    'https://example.com/definitely-not-an-audio-file'
  ].join('\n'));
  console.log(`추가된 항목: ${audioResult.added}`);
  startAll();
  const audioSettled = await waitForSettle(150000);
  const audioCounts = logItems();

  // Round 2: MP4 video at 1080p
  items = [];
  settings.format = 'mp4';
  settings.videoHeight = 1080;
  const mp4Result = addItems('https://download.samplelib.com/mp4/sample-5s.mp4');
  console.log(`추가된 항목(MP4): ${mp4Result.added}`);
  startAll();
  const mp4Settled = await waitForSettle(150000);
  let mp4Done = 0;
  for (const item of items) {
    const label = { queued: '대기', running: '진행', done: '완료', failed: '실패', cancelled: '취소' }[item.status] || item.status;
    console.log(`[${label}] (${item.format} ${item.videoHeight}p) ${item.title} :: ${item.outputPath || item.detail || ''}`);
    if (item.status === 'done') mp4Done += 1;
  }
  const mp4Item = items.find((item) => item.status === 'done');
  const streams = mp4Item ? probeMedia(mp4Item.outputPath) : null;
  const videoStream = streams ? streams.find((stream) => stream.codec_type === 'video') : null;
  const audioStream = streams ? streams.find((stream) => stream.codec_type === 'audio') : null;
  const probeOk = !streams || Boolean(
    videoStream && audioStream &&
    videoStream.codec_name === 'h264' && videoStream.height === 1080 &&
    audioStream.codec_name === 'aac'
  );
  if (streams) {
    console.log(`MP4 검증: video=${videoStream && videoStream.codec_name}/${videoStream && videoStream.height}p, audio=${audioStream && audioStream.codec_name}`);
  }

  const ok = audioSettled && mp4Settled &&
    audioResult.added === 3 && audioCounts.successes === 2 && audioCounts.failures === 1 &&
    mp4Result.added === 1 && mp4Done === 1 && probeOk;

  if (ok) {
    console.log('자체 테스트 통과: 오디오 2건 성공·실패 1건 감지, MP4 1080p(H.264/AAC) 1건 성공');
    app.exit(0);
  } else {
    console.log(`자체 테스트 실패: 오디오 추가 ${audioResult.added} 성공 ${audioCounts.successes} 실패 ${audioCounts.failures}, MP4 추가 ${mp4Result.added} 완료 ${mp4Done} probe=${probeOk}`);
    app.exit(1);
  }
}

// ------------------------------------------------------------------- CLI

function parseCliArgs(argv) {
  const options = {
    url: null,
    format: 'flac',
    videoHeight: 1080,
    outputDir: defaultOutputDir(),
    cookiesFile: '',
    cookiesBrowser: '',
    cookiesFromBrowser: ''
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--cookies') {
      options.cookiesFile = String(argv[i + 1] || '');
      i += 1;
    } else if (arg === '--cookies-from-browser') {
      options.cookiesFromBrowser = String(argv[i + 1] || '');
      i += 1;
    } else if (arg === '-f' || arg === '--format') {
      const value = String(argv[i + 1] || '').toLowerCase();
      i += 1;
      if (FORMATS.includes(value)) options.format = value;
    } else if (arg === '-r' || arg === '--resolution') {
      const value = String(argv[i + 1] || '').toLowerCase();
      i += 1;
      if (value === 'best') options.videoHeight = 0;
      else if (/^\d+$/.test(value)) options.videoHeight = Number(value);
    } else if (arg === '-o' || arg === '--out') {
      const value = argv[i + 1];
      i += 1;
      if (value) options.outputDir = value.replace(/^~(?=$|[\\/])/, os.homedir());
    } else if (!arg.startsWith('-') && !options.url) {
      options.url = arg;
    }
  }
  return options;
}

async function runCli(argv) {
  app.setPath('userData', path.join(os.tmpdir(), 'audiodl-cli'));
  loadSettings();
  const options = parseCliArgs(argv);
  const usage = '사용법: AudioDL --cli <URL> [-f flac|wav|mp3|copy|mp4] [-r 2160|1440|1080|720|480|360|best] [-o 저장폴더] [--cookies cookies.txt | --cookies-from-browser chrome[:Profile 1]]';
  if (!options.url || !/^https?:\/\//i.test(options.url)) {
    console.log(usage);
    app.exit(options.url ? 1 : 0);
    return;
  }
  if (!toolsAvailable()) {
    console.log('오류: yt-dlp 또는 ffmpeg를 찾을 수 없습니다. 설정에서 경로를 확인하세요.');
    app.exit(1);
    return;
  }
  settings.format = options.format;
  settings.videoHeight = options.videoHeight;
  settings.outputDir = options.outputDir;
  settings.maxConcurrent = 1;
  settings.cookiesFile = options.cookiesFile;
  settings.cookieBrowser = 'none';
  settings.cookieProfile = '';
  if (!options.cookiesFile && options.cookiesFromBrowser) {
    const [browser, ...rest] = options.cookiesFromBrowser.split(':');
    if (COOKIE_BROWSERS.includes(browser) && browser !== 'none') {
      settings.cookieBrowser = browser;
      settings.cookieProfile = rest.join(':');
    }
  }
  addItems(options.url);
  console.log('다운로드 준비 중');
  startAll();

  let lastPercent = -1;
  const progressTimer = setInterval(() => {
    const item = items[0];
    if (item && item.status === 'running') {
      const percent = Math.floor(item.progress * 100);
      if (percent !== lastPercent && percent >= 0) {
        lastPercent = percent;
        const extras = [item.speed, item.eta ? `ETA ${item.eta}` : ''].filter(Boolean).join(' ');
        console.log(`진행 ${percent}%${extras ? ` ${extras}` : ''}`);
      }
    }
  }, 200);

  const settled = await waitForSettle(30 * 60 * 1000);
  clearInterval(progressTimer);
  const item = items[0];
  if (!settled || !item) {
    console.log('실패: 시간이 초과되었습니다.');
    app.exit(1);
    return;
  }
  if (item.status === 'done') {
    if (item.title) console.log(`제목: ${item.title}`);
    console.log(`완료: ${item.outputPath || settings.outputDir}`);
    app.exit(0);
  } else {
    console.log(`실패: ${item.detail || item.status}`);
    app.exit(1);
  }
}

// ---------------------------------------------------------------- startup

const snapshotArg = process.argv.find((arg) => arg.startsWith('--snapshot='));
const wantsSnapshot = process.argv.includes('--snapshot') || Boolean(snapshotArg);
const wantsSelfTest = process.argv.includes('--selftest') || process.argv.some((arg) => arg.startsWith('--selftest='));
const cliIndex = process.argv.indexOf('--cli');
const wantsCli = cliIndex !== -1;

app.whenReady().then(() => {
  if (wantsCli) {
    runCli(process.argv.slice(cliIndex + 1)).catch((error) => {
      console.error('CLI 오류:', error);
      app.exit(1);
    });
    return;
  }
  if (wantsSelfTest) {
    runSelfTest().catch((error) => {
      console.error('자체 테스트 오류:', error);
      app.exit(1);
    });
    return;
  }
  loadSettings();
  registerIpc();
  if (wantsSnapshot) {
    const argIndex = process.argv.indexOf('--snapshot');
    const snapshotPath = snapshotArg
      ? snapshotArg.slice('--snapshot='.length)
      : (argIndex >= 0 ? process.argv[argIndex + 1] : path.join(os.tmpdir(), 'audiodl-ui.png'));
    loadSnapshotState();
    createWindow({ snapshot: snapshotPath });
    return;
  }
  createWindow();
});

app.on('window-all-closed', () => {
  for (const task of tasks.values()) {
    task.cancelled = true;
    killChild(task.child);
  }
  app.quit();
});
