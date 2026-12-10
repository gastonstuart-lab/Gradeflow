import React, { useCallback, useEffect, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { Excalidraw, MainMenu, exportToBlob, loadFromBlob, serializeAsJSON } from '@excalidraw/excalidraw';
import '@excalidraw/excalidraw/index.css';
import { CLASSROOM_STICKERS, ClassroomSticker, stickerToDataUrl } from './stickers';
import './style.css';

type BoardAPI = Parameters<NonNullable<React.ComponentProps<typeof Excalidraw>['excalidrawAPI']>>[0];
type Mode = 'board' | 'pdf';
const assetBase = location.pathname.startsWith('/teaching-studio/') ? '/teaching-studio/' : '/';
const params = new URLSearchParams(location.search);
const classId = params.get('classId');
const inWorkspace = window.parent !== window && params.get('workspace') === '1';
function markWorkspaceWork(hasWork: boolean) {
  if (inWorkspace) document.documentElement.dataset.gradeflowHasWork = String(hasWork);
}
const classRoute = classId ? '/os/class/' + encodeURIComponent(classId) : '/os/classes';
const draftStorageKey = `gradeflow_studio_draft_v1:${classId || 'default'}`;
const pinStorageKey = 'gradeflow_studio_bar_pinned_v1';

interface SavedDraft {
  savedAt: string;
  payload: string;
}

function readLocalDraft(): SavedDraft | null {
  try {
    const raw = localStorage.getItem(draftStorageKey);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as SavedDraft;
    if (!parsed || typeof parsed.payload !== 'string') return null;
    const scene = JSON.parse(parsed.payload);
    const activeElements = Array.isArray(scene?.elements)
      ? scene.elements.filter((el: { isDeleted?: boolean }) => !el?.isDeleted)
      : [];
    if (activeElements.length === 0) return null;
    return parsed;
  } catch {
    return null;
  }
}
function AppNavigation() {
  return <nav className="app-navigation" aria-label="GradeFlow navigation">
    {[['Home', '/os/home'], ['Planner', '/os/planner'], ['Classroom', classId ? classRoute + '/classroom' : classRoute], ['Gradebook', classId ? classRoute + '/gradebook' : classRoute]].map(([label, href]) =>
      <a key={label} href={href} target="_blank" rel="noopener noreferrer">{label}</a>)}
    <small>Opens GradeFlow in another tab · your writing stays here</small>
  </nav>;
}

function download(blob: Blob, name: string) {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a'); link.href = url; link.download = name;
  link.click(); setTimeout(() => URL.revokeObjectURL(url), 30000);
}

type StudioMenu = 'file' | 'insert' | 'teaching' | 'view';

function TeachingTools({ visible, pinned, onPin, onTimerUpdate }: {
  visible: boolean; pinned: boolean; onPin: () => void;
  onTimerUpdate: (value: string | null) => void;
}) {
  const [seconds, setSeconds] = useState(300);
  const [duration, setDuration] = useState(300);
  const [running, setRunning] = useState(false);
  const deadline = useRef(0);
  const [signal, setSignal] = useState('Listen');
  const [dice, setDice] = useState(1);
  useEffect(() => {
    if (!running) return;
    const tick = () => {
      const remaining = Math.max(0, Math.ceil((deadline.current - Date.now()) / 1000));
      setSeconds(remaining); if (!remaining) setRunning(false);
    };
    const id = window.setInterval(tick, 200); tick();
    return () => clearInterval(id);
  }, [running]);
  const clock = seconds ? `${Math.floor(seconds / 60).toString().padStart(2, '0')}:${(seconds % 60).toString().padStart(2, '0')}` : 'Time is up';
  useEffect(() => {
    onTimerUpdate(running || seconds !== duration ? clock : null);
  }, [clock, running, seconds, duration, onTimerUpdate]);
  return <aside id="studio-teaching-panel" className={`studio-menu-panel teaching-panel ${pinned ? 'teaching-pinned' : ''}`} aria-label="Teaching controls" hidden={!visible}>
    <div className="teaching-panel-heading"><strong>Teaching tools</strong><button onClick={onPin} aria-pressed={pinned}>{pinned ? 'Unpin tools' : 'Pin tools'}</button></div>
    <div className="teaching-tools">
    <span className="tool-label">ACTIVITY TIMER</span>
    <output className="clock" aria-label="Time remaining">{clock}</output>
    <button onClick={() => { if (!running) deadline.current = Date.now() + seconds * 1000; setRunning(!running); }} disabled={!seconds}>{running ? 'Pause' : 'Start'}</button>
    <button onClick={() => { setRunning(false); setSeconds(duration); }}>Reset</button>
    <select aria-label="Timer duration" value={duration} onChange={e => { const value = Number(e.target.value); setDuration(value); setSeconds(value); setRunning(false); }}>
      {[1, 3, 5, 10, 15].map(n => <option value={n * 60} key={n}>{n} min</option>)}
    </select>
    <span className="divider" />
    {['Listen', 'Get ready', 'Discuss'].map((label, index) => <button key={label} className={`signal signal-${index}`} aria-pressed={signal === label} onClick={() => setSignal(label)}><i />{label}</button>)}
    <span className="divider" />
    <button onClick={() => { const values = crypto.getRandomValues(new Uint32Array(1)); setDice(values[0] % 6 + 1); }}>Roll dice <strong>{dice}</strong></button>
    </div>
  </aside>;
}

function App() {
  const [mode, setMode] = useState<Mode>('board');
  const [dark, setDark] = useState(() => inWorkspace && matchMedia('(prefers-color-scheme: dark)').matches);
  const [openMenu, setOpenMenu] = useState<StudioMenu | null>(null);
  const [teachingPinned, setTeachingPinned] = useState(false);
  const [timerSummary, setTimerSummary] = useState<string | null>(null);
  const [focus, setFocus] = useState(false);
  const [nativeFullscreen, setNativeFullscreen] = useState(false);
  const [controlsOpen, setControlsOpen] = useState(false);
  const menuButton = useRef<HTMLElement | null>(null);
  const [barPinned, setBarPinned] = useState(() => {
    try { return localStorage.getItem(pinStorageKey) !== 'false'; } catch { return true; }
  });
  const [stickersOpen, setStickersOpen] = useState(false);
  const [stickerQuery, setStickerQuery] = useState('');
  const [pendingDraft, setPendingDraft] = useState<SavedDraft | null>(() => readLocalDraft());
  const [ready, setReady] = useState(false);
  const [status, setStatus] = useState('Local auto-save enabled — download a board file for permanent archive.');
  const [pdf, setPdf] = useState<{ url: string; name: string } | null>(null);
  const api = useRef<BoardAPI | null>(null);
  const boardInput = useRef<HTMLInputElement>(null);
  const imageInput = useRef<HTMLInputElement>(null);
  const pdfInput = useRef<HTMLInputElement>(null);
  const dirty = useRef(false);
  const sceneVersion = useRef('');
  const saveTimer = useRef<number | null>(null);
  const connect = useCallback((value: BoardAPI) => { api.current = value; setReady(true); }, []);
  useEffect(() => {
    const changed = () => {
      const active = document.fullscreenElement === document.documentElement;
      setNativeFullscreen(active);
      setFocus(active);
      setControlsOpen(false);
    };
    // Native Escape is handled by the browser's fullscreenchange event.
    const escape = (event: KeyboardEvent) => {
      if (event.key === 'Escape' && !document.fullscreenElement) {
        setFocus(false); setControlsOpen(false);
      }
    };
    document.addEventListener('fullscreenchange', changed);
    window.addEventListener('keydown', escape);
    return () => { document.removeEventListener('fullscreenchange', changed); window.removeEventListener('keydown', escape); };
  }, []);
  useEffect(() => {
    if (!openMenu) return;
    const dismiss = (event: PointerEvent) => {
      if (event.target instanceof Element &&
          !event.target.closest('.studio-menu, .studio-menu-panel')) setOpenMenu(null);
    };
    const escape = (event: KeyboardEvent) => {
      if (event.key !== 'Escape') return;
      event.stopPropagation();
      setOpenMenu(null);
      menuButton.current?.focus();
    };
    document.addEventListener('pointerdown', dismiss, true);
    document.addEventListener('keydown', escape, true);
    return () => {
      document.removeEventListener('pointerdown', dismiss, true);
      document.removeEventListener('keydown', escape, true);
    };
  }, [openMenu]);
  useEffect(() => { setOpenMenu(null); }, [focus, controlsOpen, mode]);
  function toggleMenu(menu: StudioMenu, event: React.MouseEvent<HTMLButtonElement>) {
    menuButton.current = event.currentTarget;
    setOpenMenu(current => current === menu ? null : menu);
  }
  function menuAction(action: () => void) {
    setOpenMenu(null);
    action();
    menuButton.current?.focus();
  }
  async function leaveFullscreen() {
    try {
      await document.exitFullscreen();
    } catch {
      setControlsOpen(true);
      setStatus('Could not leave browser full screen. Use Escape to exit.');
    }
  }
  async function fullscreen() {
    if (document.fullscreenElement) { await leaveFullscreen(); return; }
    try {
      await document.documentElement.requestFullscreen();
      if (document.fullscreenElement !== document.documentElement) {
        throw new Error('Fullscreen not activated');
      }
    } catch {
      // Keep the warning visible; focus mode is not true fullscreen.
      setFocus(false); setControlsOpen(false);
      setStatus('Browser full screen is unavailable. Use Hide controls for focus mode, or F11 on desktop.');
    }
  }
  function toggleFocus() {
    if (document.fullscreenElement) { void leaveFullscreen(); return; }
    setFocus(value => !value); setControlsOpen(false);
  }
  useEffect(() => {
    if (!inWorkspace) return;
    const mode = matchMedia('(prefers-color-scheme: dark)');
    const update = () => setDark(mode.matches);
    mode.addEventListener('change', update);
    return () => mode.removeEventListener('change', update);
  }, []);
  useEffect(() => {
    document.documentElement.dataset.theme = dark ? 'dark' : 'light';
  }, [dark]);
  useEffect(() => () => { if (pdf) URL.revokeObjectURL(pdf.url); }, [pdf]);
  useEffect(() => {
    if (inWorkspace) return;
    const warn = (event: BeforeUnloadEvent) => {
      if (dirty.current || pdf) { event.preventDefault(); event.returnValue = ''; }
    };
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [pdf]);

  async function openBoard(file?: File) {
    if (!file || !api.current) return;
    if (file.size > 25 * 1024 * 1024) { setStatus('Choose a board file smaller than 25 MB.'); return; }
    if (dirty.current && !confirm('Save your current board before replacing it. Open this board anyway?')) return;
    try {
      const scene = await loadFromBlob(file, null, null);
      if (!api.current) return;
      api.current.resetScene();
      api.current.updateScene({ elements: scene.elements, appState: { ...scene.appState, theme: dark ? 'dark' : 'light' } });
      if (scene.files) api.current.addFiles(Object.values(scene.files));
      api.current.scrollToContent(); dirty.current = false;
      setStatus(`Opened ${file.name}. Save a board file to keep further edits.`);
    } catch { setStatus('Could not open this board. Use an Excalidraw board file; your current board was not replaced.'); }
  }
  function saveBoard() {
    if (!api.current) return;
    download(new Blob([serializeAsJSON(api.current.getSceneElements(), api.current.getAppState(), api.current.getFiles(), 'local')], { type: 'application/json' }), 'GradeFlow-lesson.excalidraw');
    dirty.current = false; setStatus('Editable board download started. Check your Downloads folder.');
  }
  async function savePng() {
    if (!api.current) return;
    try {
      const blob = await exportToBlob({ elements: api.current.getSceneElements(), appState: { ...api.current.getAppState(), exportBackground: true }, files: api.current.getFiles(), mimeType: 'image/png' });
      download(blob, 'GradeFlow-lesson.png'); setStatus('PNG download started. Save a board file too if you want to edit it later.');
    } catch { setStatus('Could not export an image. Add something to the board and try again.'); }
  }
  useEffect(() => () => { if (saveTimer.current) window.clearTimeout(saveTimer.current); }, []);
  useEffect(() => {
    try { localStorage.setItem(pinStorageKey, barPinned ? 'true' : 'false'); } catch { /* ignore storage errors */ }
  }, [barPinned]);

  useEffect(() => { markWorkspaceWork(dirty.current || !!pdf); }, [pdf, status]);

  function scheduleDraftSave() {
    markWorkspaceWork(true);
    if (saveTimer.current) window.clearTimeout(saveTimer.current);
    saveTimer.current = window.setTimeout(() => {
      if (!api.current) return;
      try {
        const elements = api.current.getSceneElements();
        const activeCount = elements.filter(e => !e.isDeleted).length;
        if (activeCount === 0) {
          localStorage.removeItem(draftStorageKey);
          return;
        }
        const payload = serializeAsJSON(elements, api.current.getAppState(), api.current.getFiles(), 'local');
        const savedAt = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
        localStorage.setItem(draftStorageKey, JSON.stringify({ savedAt, payload }));
        setPendingDraft(null);
        setStatus(`Draft saved locally at ${savedAt}.`);
      } catch {
        setStatus('Local draft storage full — export a board file to keep your changes.');
      }
    }, 800);
  }

  function restoreLocalDraft() {
    if (!pendingDraft || !api.current) return;
    try {
      const scene = JSON.parse(pendingDraft.payload);
      api.current.resetScene();
      if (scene.files) api.current.addFiles(Object.values(scene.files));
      api.current.updateScene({
        elements: Array.isArray(scene.elements) ? scene.elements : [],
        appState: { ...(scene.appState || {}), theme: dark ? 'dark' : 'light' },
      });
      api.current.scrollToContent();
      dirty.current = false;
      setPendingDraft(null);
      setStatus(`Restored local draft from ${pendingDraft.savedAt}.`);
    } catch {
      localStorage.removeItem(draftStorageKey);
      setPendingDraft(null);
      setStatus('Saved draft could not be restored cleanly.');
    }
  }

  function dismissLocalDraft() {
    try { localStorage.removeItem(draftStorageKey); } catch { /* ignore */ }
    setPendingDraft(null);
    setStatus('Previous local draft dismissed.');
  }

  async function insertImageFromDataUrl(dataUrl: string, mimeType: string, label: string, defaultWidth = 220, defaultHeight = 180) {
    if (!api.current) return;
    const dimensions = await new Promise<{ width: number; height: number }>(resolve => {
      const img = new Image();
      img.onload = () => resolve({
        width: img.naturalWidth > 0 ? Math.min(img.naturalWidth, 420) : defaultWidth,
        height: img.naturalHeight > 0 ? Math.min(img.naturalHeight, 420) : defaultHeight,
      });
      img.onerror = () => resolve({ width: defaultWidth, height: defaultHeight });
      img.src = dataUrl;
    });
    const fileId = `img-${Date.now()}-${Math.random().toString(36).slice(2, 8)}` as never;
    const appState = api.current.getAppState();
    const centerX = (-appState.scrollX + window.innerWidth * 0.45) - dimensions.width / 2;
    const centerY = (-appState.scrollY + window.innerHeight * 0.35) - dimensions.height / 2;
    api.current.addFiles([{
      id: fileId,
      dataURL: dataUrl as never,
      mimeType: mimeType as never,
      created: Date.now(),
    }]);
    const imageElement = {
      type: 'image',
      id: `el-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`,
      x: Math.round(centerX),
      y: Math.round(centerY),
      width: dimensions.width,
      height: dimensions.height,
      angle: 0,
      strokeColor: 'transparent',
      backgroundColor: 'transparent',
      fillStyle: 'solid',
      strokeWidth: 1,
      strokeStyle: 'solid',
      roughness: 0,
      opacity: 100,
      groupIds: [],
      frameId: null,
      roundness: null,
      seed: Math.floor(Math.random() * 100000),
      version: 1,
      versionNonce: Math.floor(Math.random() * 100000),
      isDeleted: false,
      boundElements: null,
      updated: Date.now(),
      link: null,
      locked: false,
      status: 'saved',
      fileId,
      scale: [1, 1],
    } as never;
    api.current.updateScene({
      elements: [...api.current.getSceneElements(), imageElement],
    });
    dirty.current = true;
    scheduleDraftSave();
    setStatus(`Inserted ${label} onto canvas.`);
  }

  function insertLocalImageFile(file?: File) {
    if (!file) return;
    if (file.size > 10 * 1024 * 1024) {
      setStatus('Choose an image smaller than 10 MB.');
      return;
    }
    const reader = new FileReader();
    reader.onload = () => {
      if (typeof reader.result === 'string') {
        void insertImageFromDataUrl(reader.result, file.type || 'image/png', file.name);
      }
    };
    reader.readAsDataURL(file);
  }

  function insertSticker(sticker: ClassroomSticker) {
    setStickersOpen(false);
    void insertImageFromDataUrl(
      stickerToDataUrl(sticker.svg),
      'image/svg+xml',
      sticker.label,
      sticker.width,
      sticker.height,
    );
  }

  function openPdf(file?: File) {
    if (!file) return;
    if (!file.name.toLowerCase().endsWith('.pdf') || file.size > 50 * 1024 * 1024) { setStatus('Choose a PDF smaller than 50 MB. Save Word or PowerPoint documents as PDF first.'); return; }
    if (pdf && !confirm('Save your annotated PDF before opening another. Continue?')) return;
    setPdf({ name: file.name, url: URL.createObjectURL(file) }); setMode('pdf');
    setStatus('Use the PDF editor’s pen, highlighter and text tools. Download from its toolbar to save your annotated copy.');
  }
  return <div className={`studio ${inWorkspace ? 'inside-workspace' : ''} ${focus ? 'focus-mode' : ''} ${controlsOpen ? 'controls-open' : ''}`}>
    <div id="studio-controls" className="studio-controls" ref={node => { node?.toggleAttribute('inert', focus && !controlsOpen); }}>
    <header className="studio-header compact-studio-bar">
      <div className="brand"><span className="brand-mark">G</span><div><h1>Teaching Studio</h1><p>GradeFlow · Teaching Studio</p></div></div>
      <nav className="tabs" aria-label="Editor mode">
        <button aria-pressed={mode === 'board'} onClick={() => setMode('board')}>Whiteboard</button>
        <button aria-pressed={mode === 'pdf'} onClick={() => setMode('pdf')}>Annotate PDF</button>
      </nav>
      <div className="compact-document-actions">
        {mode === 'board' ? <>
          <div className="studio-menu">
            <button aria-expanded={openMenu === 'file'} aria-controls="studio-file-panel" onClick={event => toggleMenu('file', event)}>File <span aria-hidden="true">▾</span></button>
            <div className="studio-menu-panel document-menu" id="studio-file-panel" hidden={openMenu !== 'file'}>
              <button disabled={!ready} onClick={() => menuAction(() => boardInput.current?.click())}>Open board</button>
              <button disabled={!ready} onClick={() => menuAction(saveBoard)}>Save board</button>
              <button disabled={!ready} onClick={() => menuAction(() => { void savePng(); })}>Export PNG</button>
            </div>
          </div>
          <div className="studio-menu">
            <button aria-expanded={openMenu === 'insert'} aria-controls="studio-insert-panel" onClick={event => toggleMenu('insert', event)}>Insert <span aria-hidden="true">▾</span></button>
            <div className="studio-menu-panel document-menu" id="studio-insert-panel" hidden={openMenu !== 'insert'}>
              <button disabled={!ready} onClick={() => menuAction(() => imageInput.current?.click())}>Insert image</button>
              <button disabled={!ready} aria-pressed={stickersOpen} onClick={() => menuAction(() => setStickersOpen(v => !v))}>Stickers</button>
            </div>
          </div>
        </> : <>
          <button className="primary" onClick={() => pdfInput.current?.click()}>Open PDF</button>
          <span className="filename" title={pdf?.name}>{pdf?.name ?? 'PDFs stay in your browser'}</span>
        </>}
      </div>
      <div className="header-actions compact-header-actions">
        {timerSummary && <output className="timer-summary" aria-label="Activity timer summary">{timerSummary}</output>}
        <div className="studio-menu teaching-menu">
          <button aria-expanded={openMenu === 'teaching' || teachingPinned} aria-controls="studio-teaching-panel" onClick={event => {
            if (teachingPinned) { setTeachingPinned(false); setOpenMenu(null); }
            else toggleMenu('teaching', event);
          }}>Teaching tools <span aria-hidden="true">▾</span></button>
        </div>
        <div className="studio-menu">
          <button aria-expanded={openMenu === 'view'} aria-controls="studio-view-panel" onClick={event => toggleMenu('view', event)}>View <span aria-hidden="true">▾</span></button>
          <div className="studio-menu-panel document-menu view-menu" id="studio-view-panel" hidden={openMenu !== 'view'}>
            <button onClick={() => menuAction(() => setBarPinned(v => !v))} aria-pressed={barPinned} title="Keep top bar anchored or auto-hide when drawing">{barPinned ? 'Bar pinned' : 'Auto-hide bar'}</button>
            {!inWorkspace && <button onClick={() => menuAction(() => setDark(!dark))}>{dark ? 'Light theme' : 'Dark theme'}</button>}
            <button onClick={() => menuAction(toggleFocus)}>{focus ? 'Leave focus mode' : 'Hide controls'}</button>
          </div>
        </div>
        <button onClick={() => { setOpenMenu(null); void fullscreen(); }} aria-pressed={nativeFullscreen}>{nativeFullscreen ? 'Exit full screen' : 'Full screen'}</button>
      </div>
    </header>
    {pendingDraft && ready && mode === 'board' && (
      <div className="draft-banner" role="region" aria-label="Local draft recovery">
        <span>Unsaved board draft available ({pendingDraft.savedAt}).</span>
        <div className="draft-actions">
          <button className="primary" onClick={restoreLocalDraft}>Restore draft</button>
          <button onClick={dismissLocalDraft}>Dismiss</button>
        </div>
      </div>
    )}
    {stickersOpen && mode === 'board' && (
      <div className="sticker-popover" role="dialog" aria-label="Classroom stickers and math templates">
        <div className="sticker-popover-header">
          <input
            type="search"
            value={stickerQuery}
            onChange={e => setStickerQuery(e.target.value)}
            placeholder="Filter stamps (grid, fraction, star...)"
            aria-label="Filter classroom stickers"
          />
          <button onClick={() => setStickersOpen(false)}>Close</button>
        </div>
        <div className="sticker-grid">
          {CLASSROOM_STICKERS.filter(s => {
            const q = stickerQuery.trim().toLowerCase();
            return !q || s.label.toLowerCase().includes(q) || s.keywords.toLowerCase().includes(q);
          }).map(sticker => (
            <button key={sticker.id} className="sticker-item" onClick={() => insertSticker(sticker)}>
              <img src={stickerToDataUrl(sticker.svg)} alt="" />
              <span>{sticker.label}</span>
            </button>
          ))}
        </div>
        <small className="sticker-note">Offline classroom stamps &amp; local image insert · External web GIF/stock search is disabled without API approval.</small>
      </div>
    )}
    <input ref={boardInput} data-testid="board-file" type="file" accept=".excalidraw,application/json" hidden onChange={e => { void openBoard(e.target.files?.[0]); e.target.value = ''; }} />
    <input ref={imageInput} data-testid="image-file" type="file" accept="image/png,image/jpeg,image/webp,image/svg+xml" hidden onChange={e => { insertLocalImageFile(e.target.files?.[0]); e.target.value = ''; }} />
    <input ref={pdfInput} data-testid="pdf-file" type="file" accept="application/pdf,.pdf" hidden onChange={e => { openPdf(e.target.files?.[0]); e.target.value = ''; }} />
    <TeachingTools visible={openMenu === 'teaching' || teachingPinned} pinned={teachingPinned} onPin={() => {
      setTeachingPinned(v => !v);
      setOpenMenu(null);
    }} onTimerUpdate={setTimerSummary} />
    </div>
    {focus && timerSummary && <output className="focus-timer-summary timer-summary" aria-label="Activity timer in focus mode">{timerSummary}</output>}
    {focus && <button className="controls-tab" aria-controls="studio-controls" aria-expanded={controlsOpen} onClick={() => setControlsOpen(!controlsOpen)}>{controlsOpen ? 'Hide controls ▴' : 'Show controls ▾'}</button>}
    <main className="editors" onPointerDown={() => { setOpenMenu(null); setStickersOpen(false); if (!barPinned && !focus) { setFocus(true); setControlsOpen(false); } }}>
      <section className={`editor-layer ${mode === 'board' ? '' : 'inactive'}`} aria-label="Whiteboard editor" aria-hidden={mode !== 'board'}>
        <Excalidraw excalidrawAPI={connect} theme={dark ? 'dark' : 'light'} name="GradeFlow lesson"
          initialData={{ appState: { penMode: true, currentItemRoughness: 0, currentItemFontFamily: 2, viewBackgroundColor: '#fffef8' } }}
          onChange={elements => { const version = elements.map(element => `${element.id}:${element.version}:${element.isDeleted}`).join('|'); if (version !== sceneVersion.current) { sceneVersion.current = version; dirty.current = true; scheduleDraftSave(); } }}
          validateEmbeddable={() => false}>
          <MainMenu><MainMenu.DefaultItems.ClearCanvas /></MainMenu>
        </Excalidraw>
      </section>
      <section className={`editor-layer pdf-layer ${mode === 'pdf' ? '' : 'inactive'}`} aria-label="PDF editor" aria-hidden={mode !== 'pdf'}>
        {pdf ? <iframe key={pdf.url} title="PDF annotation editor" src={`${assetBase}pdfjs/web/viewer.html?file=${encodeURIComponent(pdf.url)}&gradeflowFilename=${encodeURIComponent(pdf.name)}`} allowFullScreen /> :
          <div className="empty-pdf"><span className="document-symbol">PDF</span><h2>Open a worksheet. Teach straight onto it.</h2><p>Write with your pen, highlight passages, add notes and save an annotated copy.</p><button className="primary" onClick={() => pdfInput.current?.click()}>Choose a PDF</button><small>For Word or PowerPoint, save as PDF first.</small></div>}
      </section>
    </main>
    {!inWorkspace && <AppNavigation />}
    <footer className="status" role="status" aria-label="Save and file status">{status}</footer>
  </div>;
}

createRoot(document.getElementById('root')!).render(<App />);
