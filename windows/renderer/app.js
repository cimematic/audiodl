(() => {
  'use strict';

  const api = window.audioDL;
  const FORMAT_LABELS = { flac: 'FLAC', wav: 'WAV', mp3: 'MP3', copy: '원본', mp4: 'MP4' };
  const FORMAT_DETAILS = {
    flac: '무손실 압축 (권장)',
    wav: '무압축 무손실 (용량 큼)',
    mp3: 'MP3 VBR 최고 음질',
    copy: '원본 오디오 형식 유지 (재인코딩 없음)',
    mp4: '동영상 파일 (H.264/AAC 우선)'
  };
  const STATUS_CHIP = { queued: '대기', running: '진행 중', done: '완료', failed: '실패', cancelled: '취소' };

  const el = (id) => document.getElementById(id);
  const dom = {
    folderBtn: el('folderBtn'),
    folderName: el('folderName'),
    settingsBtn: el('settingsBtn'),
    urlInput: el('urlInput'),
    pasteBtn: el('pasteBtn'),
    addBtn: el('addBtn'),
    queue: el('queue'),
    formatPicker: el('formatPicker'),
    resolutionSelect: el('resolutionSelect'),
    formatDetail: el('formatDetail'),
    summary: el('summary'),
    clearBtn: el('clearBtn'),
    stopBtn: el('stopBtn'),
    startBtn: el('startBtn'),
    toast: el('toast'),
    dropOverlay: el('dropOverlay'),
    settingsModal: el('settingsModal'),
    closeSettings: el('closeSettings'),
    ytdlpInput: el('ytdlpInput'),
    ffmpegInput: el('ffmpegInput'),
    autoToolsBtn: el('autoToolsBtn'),
    checkToolsBtn: el('checkToolsBtn'),
    toolVersions: el('toolVersions'),
    settingsOutputPath: el('settingsOutputPath'),
    settingsFolderBtn: el('settingsFolderBtn'),
    concurrentSelect: el('concurrentSelect'),
    embedMetaToggle: el('embedMetaToggle'),
    embedThumbToggle: el('embedThumbToggle'),
    playSoundToggle: el('playSoundToggle'),
    cookieBrowserSelect: el('cookieBrowserSelect'),
    cookieProfileField: el('cookieProfileField'),
    cookieProfileInput: el('cookieProfileInput'),
    cookiesFileInput: el('cookiesFileInput'),
    chooseCookiesBtn: el('chooseCookiesBtn'),
    appVersion: el('appVersion')
  };

  let currentState = null;
  let toastTimer = null;
  let previousStatuses = new Map();
  let audioContext = null;
  let dragDepth = 0;

  // ------------------------------------------------------------ helpers

  function escapeHtml(value) {
    return String(value == null ? '' : value)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function icon(name, extraClass) {
    return `<svg class="icon${extraClass ? ' ' + extraClass : ''}"><use href="#i-${name}"/></svg>`;
  }

  function baseName(filePath) {
    if (!filePath) return '';
    const parts = String(filePath).split(/[\\/]/).filter(Boolean);
    return parts.length ? parts[parts.length - 1] : filePath;
  }

  function formatLabel(item) {
    if (item.format === 'mp4') {
      return item.videoHeight > 0 ? `MP4 ${item.videoHeight}p` : 'MP4 최고';
    }
    return FORMAT_LABELS[item.format] || String(item.format || '').toUpperCase();
  }

  function showToast(message, duration = 2600) {
    if (!message) return;
    dom.toast.textContent = message;
    dom.toast.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => dom.toast.classList.remove('show'), duration);
  }

  function playChime() {
    try {
      if (!audioContext) audioContext = new AudioContext();
      if (audioContext.state === 'suspended') audioContext.resume();
      const now = audioContext.currentTime;
      [880, 1174.66].forEach((freq, index) => {
        const osc = audioContext.createOscillator();
        const gain = audioContext.createGain();
        osc.type = 'sine';
        osc.frequency.value = freq;
        gain.gain.setValueAtTime(0.0001, now + index * 0.11);
        gain.gain.exponentialRampToValueAtTime(0.16, now + index * 0.11 + 0.02);
        gain.gain.exponentialRampToValueAtTime(0.0001, now + index * 0.11 + 0.28);
        osc.connect(gain).connect(audioContext.destination);
        osc.start(now + index * 0.11);
        osc.stop(now + index * 0.11 + 0.32);
      });
    } catch {
      // sound is optional
    }
  }

  // ------------------------------------------------------------ rendering

  function renderItem(item) {
    const status = item.status || 'queued';
    let badge;
    if (status === 'running') badge = '<div class="badge running"><div class="spinner"></div></div>';
    else if (status === 'done') badge = `<div class="badge done">${icon('check')}</div>`;
    else if (status === 'failed') badge = `<div class="badge failed">${icon('alert')}</div>`;
    else if (status === 'cancelled') badge = `<div class="badge">${icon('x')}</div>`;
    else badge = `<div class="badge">${icon('clock')}</div>`;

    const title = item.title || item.url;
    const percent = Math.round(Math.min(Math.max(Number(item.progress) || 0, 0), 1) * 100);

    let body = '';
    if (status === 'running') {
      const meta = [`${percent}%`];
      if (item.speed) meta.push(item.speed);
      if (item.eta) meta.push(`남은 시간 ${item.eta}`);
      body += `<div class="progress-track"><div class="progress-fill" style="width:${percent}%"></div></div>`;
      body += `<div class="meta-row"><span>${escapeHtml(item.detail || '다운로드 중')}</span>${meta.map((part) => `<span>${escapeHtml(part)}</span>`).join('')}</div>`;
    } else if (status === 'done') {
      body += `<div class="item-note done">${icon('check')}<span class="filename">${escapeHtml(baseName(item.outputPath) || '저장 완료')}</span></div>`;
    } else if (status === 'failed') {
      body += `<div class="item-note error">${escapeHtml(item.detail || '다운로드에 실패했습니다.')}</div>`;
    } else if (status === 'cancelled') {
      body += '<div class="item-note">취소됨</div>';
    } else {
      body += `<div class="item-note">${escapeHtml(item.detail || '대기 중')}</div>`;
    }

    const actions = [];
    if (status === 'running' || status === 'queued') {
      actions.push(`<button class="icon-btn danger" data-action="cancel" data-id="${escapeHtml(item.id)}" title="취소">${icon('stop')}</button>`);
    }
    if (status === 'failed' || status === 'cancelled') {
      actions.push(`<button class="icon-btn" data-action="retry" data-id="${escapeHtml(item.id)}" title="다시 시도">${icon('refresh')}</button>`);
    }
    if (status === 'done') {
      actions.push(`<button class="icon-btn" data-action="reveal" data-id="${escapeHtml(item.id)}" title="파일 위치 열기">${icon('folder')}</button>`);
    }
    actions.push(`<button class="icon-btn danger" data-action="remove" data-id="${escapeHtml(item.id)}" title="목록에서 제거">${icon('x')}</button>`);

    return `
      <div class="item" data-id="${escapeHtml(item.id)}" data-status="${status}">
        ${badge}
        <div class="item-main">
          <div class="item-head">
            <span class="item-title" title="${escapeHtml(title)}">${escapeHtml(title)}</span>
            <span class="chip ${status}">${STATUS_CHIP[status] || status}</span>
            <span class="spacer"></span>
            <span class="format-badge">${escapeHtml(formatLabel(item))}</span>
          </div>
          <div class="item-url" title="${escapeHtml(item.url)}">${escapeHtml(item.url)}</div>
          ${body}
        </div>
        <div class="item-actions">${actions.join('')}</div>
      </div>`;
  }

  function renderEmpty() {
    return `
      <div class="empty-state">
        <div class="empty-icon">
          <svg viewBox="0 0 24 24"><path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/></svg>
        </div>
        <h2>아직 다운로드할 항목이 없어요</h2>
        <p>위에 URL을 붙여넣고 추가하거나, 파일을 이 창에 끌어다 놓으세요.
urls.txt 파일에 URL을 한 줄씩 적어 드롭해도 됩니다.</p>
        <div class="chips">
          <span class="chip">FLAC</span>
          <span class="chip">WAV</span>
          <span class="chip">MP3</span>
          <span class="chip">원본</span>
          <span class="chip">MP4</span>
        </div>
      </div>`;
  }

  function renderQueue(state, animate) {
    const scrollTop = dom.queue.scrollTop;
    const items = state.items || [];
    dom.queue.innerHTML = items.length ? items.map(renderItem).join('') : renderEmpty();
    dom.queue.scrollTop = scrollTop;

    const finishedIds = new Set(items.filter((item) => item.status === 'done').map((item) => item.id));
    if (state.settings.playSound) {
      for (const item of items) {
        if (item.status === 'done' && previousStatuses.get(item.id) === 'running' && animate) {
          playChime();
          break;
        }
      }
    }
    void finishedIds;
    previousStatuses = new Map(items.map((item) => [item.id, item.status]));
  }

  function renderFooter(state) {
    const settings = state.settings;
    const derived = state.derived;

    for (const button of dom.formatPicker.querySelectorAll('button')) {
      button.classList.toggle('active', button.dataset.format === settings.format);
      button.disabled = derived.isRunning;
    }
    dom.resolutionSelect.hidden = settings.format !== 'mp4';
    dom.resolutionSelect.value = String(settings.videoHeight);
    dom.resolutionSelect.disabled = derived.isRunning;
    dom.formatDetail.textContent = FORMAT_DETAILS[settings.format] || '';

    dom.folderName.textContent = baseName(settings.outputDir) || settings.outputDir;

    dom.clearBtn.hidden = !derived.hasFinishedItems || derived.isRunning;
    dom.stopBtn.hidden = !derived.isRunning;
    dom.startBtn.hidden = derived.isRunning;
    dom.startBtn.disabled = !derived.canStart;

    if (!derived.toolsAvailable) {
      dom.summary.textContent = 'yt-dlp/ffmpeg를 찾을 수 없습니다 — 설정에서 경로를 확인하세요';
      dom.summary.classList.add('error');
    } else {
      dom.summary.textContent = derived.summary || '';
      dom.summary.classList.remove('error');
    }
  }

  function syncModalFields(state) {
    const settings = state.settings;
    if (document.activeElement !== dom.ytdlpInput) dom.ytdlpInput.value = settings.ytdlpPath || '';
    if (document.activeElement !== dom.ffmpegInput) dom.ffmpegInput.value = settings.ffmpegPath || '';
    dom.settingsOutputPath.textContent = settings.outputDir || '';
    dom.concurrentSelect.value = String(settings.maxConcurrent);
    dom.embedMetaToggle.checked = Boolean(settings.embedMetadata);
    dom.embedThumbToggle.checked = Boolean(settings.embedThumbnail);
    dom.playSoundToggle.checked = Boolean(settings.playSound);
    const browser = settings.cookieBrowser || 'none';
    dom.cookieBrowserSelect.value = browser;
    dom.cookieProfileField.hidden = browser === 'none';
    if (document.activeElement !== dom.cookieProfileInput) dom.cookieProfileInput.value = settings.cookieProfile || '';
    if (document.activeElement !== dom.cookiesFileInput) dom.cookiesFileInput.value = settings.cookiesFile || '';
  }

  function applyState(state, animate = true) {
    if (!state) return;
    currentState = state;
    renderQueue(state, animate);
    renderFooter(state);
    syncModalFields(state);
    const version = (state.version) || '1.2.0';
    el('appVersion').textContent = version;
  }

  // ------------------------------------------------------------ actions

  async function addFromInput() {
    const text = dom.urlInput.value.trim();
    if (!text) return;
    const result = await api.addUrls(text);
    if (result.added > 0) {
      dom.urlInput.value = '';
      updateAddButton();
    }
    const parts = [];
    if (result.added) parts.push(`${result.added}개 추가`);
    if (result.duplicate) parts.push(`중복 ${result.duplicate}개`);
    if (result.invalid) parts.push(`잘못된 URL ${result.invalid}개`);
    if (parts.length) showToast(parts.join(' · '));
    dom.urlInput.focus();
  }

  function updateAddButton() {
    dom.addBtn.disabled = !dom.urlInput.value.trim();
  }

  async function startAll() {
    const result = await api.startAll();
    if (!result.ok) {
      if (result.error === 'tools') {
        showToast('yt-dlp 또는 ffmpeg를 찾을 수 없습니다. 설정에서 경로를 확인하세요.');
      } else if (result.error === 'empty') {
        showToast('대기 중인 항목이 없습니다.');
      }
    }
  }

  async function handleQueueClick(event) {
    const button = event.target.closest('button[data-action]');
    if (!button) return;
    const { action, id } = button.dataset;
    if (action === 'cancel') await api.cancel(id);
    else if (action === 'retry') {
      const result = await api.retry(id);
      if (result && result.error === 'tools') {
        showToast('yt-dlp 또는 ffmpeg를 찾을 수 없습니다. 설정에서 경로를 확인하세요.');
      }
    } else if (action === 'remove') await api.remove(id);
    else if (action === 'reveal') {
      const item = (currentState && currentState.items || []).find((entry) => entry.id === id);
      await api.reveal(item && item.outputPath);
    }
  }

  async function saveSetting(patch) {
    const state = await api.saveSettings(patch);
    if (state) applyState(state, false);
  }

  async function refreshToolVersions() {
    dom.toolVersions.textContent = '확인 중…';
    const versions = await api.checkTools();
    const parts = [];
    parts.push(versions.ytdlp ? `yt-dlp ${versions.ytdlp}` : 'yt-dlp 없음');
    parts.push(versions.ffmpeg ? `ffmpeg ${versions.ffmpeg}` : 'ffmpeg 없음');
    dom.toolVersions.textContent = parts.join(' · ');
  }

  function openSettings() {
    if (currentState) syncModalFields(currentState);
    dom.settingsModal.hidden = false;
    dom.ytdlpInput.focus();
    refreshToolVersions();
  }

  function closeSettings() {
    dom.settingsModal.hidden = true;
  }

  // ------------------------------------------------------------ drag & drop

  function droppedTextFromTransfer(transfer) {
    if (!transfer) return '';
    const uriList = transfer.getData('text/uri-list') || '';
    const plain = transfer.getData('text/plain') || '';
    return [uriList, plain].filter(Boolean).join('\n');
  }

  async function handleDrop(event) {
    event.preventDefault();
    dragDepth = 0;
    dom.dropOverlay.hidden = true;
    const transfer = event.dataTransfer;
    if (!transfer) return;

    const chunks = [];
    const files = Array.from(transfer.files || []);
    const textFiles = files.filter((file) => /\.(txt|urls)$/i.test(file.name) || file.type.startsWith('text/'));
    for (const file of textFiles) {
      try {
        const text = await file.text();
        if (text) chunks.push(text);
      } catch {
        // ignore unreadable file
      }
    }
    if (chunks.length === 0) {
      const text = droppedTextFromTransfer(transfer);
      if (text) chunks.push(text);
    }

    const combined = chunks.join('\n').trim();
    if (!combined) {
      showToast('추가할 URL이 없습니다.');
      return;
    }
    const result = await api.addUrls(combined);
    const parts = [];
    if (result.added) parts.push(`${result.added}개 추가`);
    if (result.duplicate) parts.push(`중복 ${result.duplicate}개`);
    if (result.invalid) parts.push(`잘못된 URL ${result.invalid}개`);
    showToast(parts.length ? parts.join(' · ') : '추가할 URL이 없습니다.');
  }

  // ------------------------------------------------------------ wiring

  function wireEvents() {
    dom.urlInput.addEventListener('input', updateAddButton);
    dom.urlInput.addEventListener('keydown', (event) => {
      if (event.key === 'Enter' && !event.isComposing) {
        event.preventDefault();
        if (dom.urlInput.value.trim()) addFromInput();
      }
    });
    dom.addBtn.addEventListener('click', addFromInput);

    dom.pasteBtn.addEventListener('click', async () => {
      const text = await api.readClipboard();
      if (text && text.trim()) {
        dom.urlInput.value = text.trim();
        updateAddButton();
        dom.urlInput.focus();
      } else {
        showToast('클립보드가 비어 있습니다.');
      }
    });

    dom.queue.addEventListener('click', handleQueueClick);
    dom.startBtn.addEventListener('click', startAll);
    dom.stopBtn.addEventListener('click', async () => {
      const result = await api.stopAll();
      if (result && result.stopped) showToast(`${result.stopped}개 작업을 중지했습니다.`);
    });
    dom.clearBtn.addEventListener('click', async () => {
      const result = await api.clearFinished();
      if (result && result.error === 'busy') showToast('진행 중인 작업이 있어 정리할 수 없습니다.');
    });

    dom.folderBtn.addEventListener('click', () => api.chooseOutputDir());
    dom.settingsBtn.addEventListener('click', openSettings);
    dom.closeSettings.addEventListener('click', closeSettings);
    dom.settingsModal.addEventListener('click', (event) => {
      if (event.target === dom.settingsModal) closeSettings();
    });
    document.addEventListener('keydown', (event) => {
      if (event.key === 'Escape' && !dom.settingsModal.hidden) closeSettings();
    });

    dom.formatPicker.addEventListener('click', (event) => {
      const button = event.target.closest('button[data-format]');
      if (!button || button.disabled) return;
      if (currentState && currentState.settings.format === button.dataset.format) return;
      saveSetting({ format: button.dataset.format });
    });
    dom.resolutionSelect.addEventListener('change', () => {
      saveSetting({ videoHeight: Number(dom.resolutionSelect.value) });
    });

    dom.settingsFolderBtn.addEventListener('click', () => api.chooseOutputDir());
    dom.autoToolsBtn.addEventListener('click', async () => {
      await api.autoTools();
      await refreshToolVersions();
      showToast('도구 경로를 자동으로 감지했습니다.');
    });
    dom.checkToolsBtn.addEventListener('click', refreshToolVersions);
    dom.ytdlpInput.addEventListener('change', () => saveSetting({ ytdlpPath: dom.ytdlpInput.value.trim() }).then(refreshToolVersions));
    dom.ffmpegInput.addEventListener('change', () => saveSetting({ ffmpegPath: dom.ffmpegInput.value.trim() }).then(refreshToolVersions));
    dom.concurrentSelect.addEventListener('change', () => saveSetting({ maxConcurrent: Number(dom.concurrentSelect.value) }));
    dom.embedMetaToggle.addEventListener('change', () => saveSetting({ embedMetadata: dom.embedMetaToggle.checked }));
    dom.embedThumbToggle.addEventListener('change', () => saveSetting({ embedThumbnail: dom.embedThumbToggle.checked }));
    dom.playSoundToggle.addEventListener('change', () => saveSetting({ playSound: dom.playSoundToggle.checked }));
    dom.cookieBrowserSelect.addEventListener('change', () => saveSetting({ cookieBrowser: dom.cookieBrowserSelect.value }));
    dom.cookieProfileInput.addEventListener('change', () => saveSetting({ cookieProfile: dom.cookieProfileInput.value.trim() }));
    dom.cookiesFileInput.addEventListener('change', () => saveSetting({ cookiesFile: dom.cookiesFileInput.value.trim() }));
    dom.chooseCookiesBtn.addEventListener('click', async () => {
      const state = await api.chooseCookiesFile();
      if (state) applyState(state, false);
    });

    window.addEventListener('dragenter', (event) => {
      if (!event.dataTransfer || !Array.from(event.dataTransfer.types || []).some((type) => ['Files', 'text/plain', 'text/uri-list'].includes(type))) return;
      event.preventDefault();
      dragDepth += 1;
      dom.dropOverlay.hidden = false;
    });
    window.addEventListener('dragover', (event) => {
      event.preventDefault();
      if (event.dataTransfer) event.dataTransfer.dropEffect = 'copy';
      if (!dom.dropOverlay.hidden) dom.dropOverlay.hidden = false;
    });
    window.addEventListener('dragleave', (event) => {
      if (dragDepth <= 0) return;
      dragDepth -= 1;
      if (dragDepth === 0) dom.dropOverlay.hidden = true;
    });
    window.addEventListener('drop', (event) => {
      handleDrop(event);
    });

    // Unlock audio on first user gesture.
    document.addEventListener('pointerdown', () => {
      try {
        if (!audioContext) audioContext = new AudioContext();
        if (audioContext.state === 'suspended') audioContext.resume();
      } catch {
        // optional
      }
    }, { once: true });
  }

  async function init() {
    wireEvents();
    api.onState((state) => applyState(state, true));
    const state = await api.getState();
    applyState(state, false);
    updateAddButton();
    dom.urlInput.focus();
  }

  init();
})();
