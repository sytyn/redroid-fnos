'use strict';

const BASE = location.pathname.replace(/\/index\.html$/, '').replace(/\/+$/, '');
const API = BASE + '/api';

let state = null;
let selected = null;
let editing = null;
let streamId = null;
let streamTimer = null;
let taskTimer = null;
let currentTaskId = null;
let currentTaskKind = null;
let currentTaskInst = null;
let currentTaskState = null;
let imageModalOpen = false;
let refreshing = false;

const $ = (id) => document.getElementById(id);
const STATE_TEXT = { running: '运行中', stopped: '已停止', missing: '未创建' };

async function req(path, opts) {
  const r = await fetch(API + path, Object.assign({ headers: { 'Content-Type': 'application/json' } }, opts));
  let data = null;
  try { data = await r.json(); } catch { data = null; }
  if (!r.ok) {
    const msg = (data && (data.msg || data.error)) || r.status;
    throw new Error(msg);
  }
  return data;
}

function toast(msg, ms = 3200) {
  const el = $('toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  clearTimeout(el._t);
  el._t = setTimeout(() => el.classList.add('hidden'), ms);
}

function fmtBytes(n) {
  if (!n && n !== 0) return '—';
  const u = ['B', 'KB', 'MB', 'GB', 'TB'];
  let i = 0; let v = n;
  while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
  return v.toFixed(v < 10 && i > 0 ? 1 : 0) + ' ' + u[i];
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

function catalogEntry(image) {
  return state && state.catalog ? state.catalog.find((c) => c.image === image) || null : null;
}

function localImage(ref) {
  return state && state.images ? state.images.find((i) => i.ref === ref) || null : null;
}

function isImageReady(it) {
  return it.imageReady !== undefined ? it.imageReady : !!localImage(it.image);
}

function inferGpu(ref) {
  const c = catalogEntry(ref);
  if (c) return c.gpu || 'guest';
  return /(?:mali|rk3588)/i.test(ref) ? 'mali' : 'guest';
}

function inferFake(ref) {
  const c = catalogEntry(ref);
  if (c) return !!c.fake;
  return /(?:a-mali|mali-wifi)/i.test(ref);
}

function inferAngle(ref) {
  const c = catalogEntry(ref);
  if (c) return !!c.angle;
  return /-angle(?:-debug)?$/i.test(ref);
}

async function refresh() {
  if (refreshing) return;
  refreshing = true;
  try {
    state = await req('/state');
  } catch (e) {
    $('sysline').textContent = '控制台不可用：' + e.message;
    setConn(false);
    $('sysConn').textContent = '离线';
    refreshing = false;
    return;
  } finally {
    refreshing = false;
  }

  renderSystem(state.system);
  $('sysline').textContent =
    `${state.system.arch} · ${state.system.cpus} 核 · 更新 ${new Date().toLocaleTimeString('zh-CN', { hour12: false })}`;

  $('chkSingle').checked = !!state.settings.singleInstance;
  $('chkExpose').checked = !!state.settings.exposeWss;

  let shouldLoadLogs = false;
  if (!selected || !state.instances.some((i) => i.id === selected)) {
    if (streamId) closeStream();
    const first = state.instances.find((i) => i.state === 'running') || state.instances[0];
    const next = first ? first.id : null;
    if (next !== selected) shouldLoadLogs = true;
    selected = next;
  }

  renderList();
  renderDetail();
  if (imageModalOpen) renderImages();
  if (shouldLoadLogs && selected) loadLogs();
}

function setConn(ok) {
  const dot = $('connDot');
  dot.classList.toggle('ok', ok);
  dot.classList.toggle('err', !ok);
}

function setMeter(textId, barId, used, total) {
  const p = total > 0 ? Math.max(0, Math.min(100, Math.round((used / total) * 100))) : 0;
  $(textId).textContent = `${fmtBytes(used)} / ${fmtBytes(total)} · ${p}%`;
  const bar = $(barId);
  bar.style.width = p + '%';
  bar.classList.toggle('warn', p >= 75 && p < 90);
  bar.classList.toggle('danger', p >= 90);
}

function renderSystem(sys) {
  setConn(true);
  $('sysConn').textContent = '在线';
  $('sysConn').className = 'sys-value ok';
  setMeter('memText', 'memBar', sys.memTotal - sys.memFree, sys.memTotal);
  setMeter('diskText', 'diskBar', sys.diskTotal - sys.diskFree, sys.diskTotal);
  $('gpuText').textContent = sys.mali ? 'Mali-G610' : '未检测到';
  $('gpuText').className = 'sys-value ' + (sys.mali ? 'ok' : 'warn');
  const ready = !!(state.wss && state.wss.ready);
  $('wssText').textContent = ready ? '就绪' : '启动中';
  $('wssText').className = 'sys-value ' + (ready ? 'ok' : 'warn');
}

function renderList() {
  const list = $('list');
  list.innerHTML = '';
  for (const it of state.instances) {
    const el = document.createElement('div');
    el.className = 'item' + (selected === it.id ? ' active' : '');
    el.tabIndex = 0;
    el.setAttribute('role', 'button');
    const ready = isImageReady(it);
    el.innerHTML = `
      <span class="dot ${it.state}"></span>
      <div class="item-main">
        <div class="item-top">
          <div class="item-name"></div>
          <span class="mini-state ${it.state}"></span>
        </div>
        <div class="item-meta"></div>
        ${ready ? '' : '<div class="item-warn">镜像未下载</div>'}
      </div>`;
    el.title = `${it.name} · ${it.image}`;
    el.querySelector('.item-name').textContent = it.name;
    el.querySelector('.mini-state').textContent = STATE_TEXT[it.state] || it.state;
    el.querySelector('.item-meta').textContent =
      `${it.width}×${it.height} · ${it.angle ? 'ANGLE' : (it.gpu === 'mali' ? 'Mali' : '软件')} · :${it.port}`;
    el.onclick = () => select(it.id);
    el.onkeydown = (e) => {
      if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); select(it.id); }
    };
    list.appendChild(el);
  }
  $('instCount').textContent = state.instances.length;
  $('sideFoot').textContent =
    `${state.instances.length} 个实例 · ${state.images.length} 个本地镜像 · 串流${state.wss && state.wss.ready ? '就绪' : '启动中'}`;
}

function select(id) {
  if (selected === id) { refresh(); loadLogs(); return; }
  selected = id;
  closeStream();
  refresh();
  loadLogs();
}

function renderDetail() {
  const it = state && state.instances.find((i) => i.id === selected);
  $('empty').classList.toggle('hidden', !!it);
  $('detail').classList.toggle('hidden', !it);
  if (!it) return;

  if (streamId && streamId !== it.id) closeStream();

  $('dName').textContent = it.name;
  $('dImage').textContent = it.image;
  const pill = $('dState');
  pill.textContent = STATE_TEXT[it.state] || it.state;
  pill.className = 'pill ' + it.state;
  $('dAdb').textContent = `adb connect ${location.hostname}:${it.port}`;

  const cat = catalogEntry(it.image);
  const ready = isImageReady(it);
  const badges = [];
  if (cat && cat.built) badges.push(['built', '自编译']);
  if (cat && cat.recommended) badges.push(['rec', '推荐']);
  if (it.angle) badges.push(['angle', 'ANGLE 渲染']);
  else if (it.gpu === 'mali') badges.push(['mali', 'Mali 渲染']);
  else badges.push(['guest', '软件渲染']);
  if (it.fake) badges.push(['fake', '假外设']);
  if (!ready) badges.push(['missing', '镜像未下载']);
  $('dBadges').innerHTML = badges.map(([cls, text]) =>
    `<span class="badge ${cls}">${escapeHtml(text)}</span>`).join('');

  const running = it.state === 'running';
  const booting = currentTaskInst === it.id && currentTaskState === 'running' &&
    (currentTaskKind === 'start' || currentTaskKind === 'restart');
  $('btnStart').disabled = running;
  $('btnStop').disabled = !running;
  $('btnStream').disabled = !(running && state.wss && state.wss.ready && !booting);
  $('btnStream').textContent = streamId === it.id ? '关闭画面' : '画面';
  $('playerSel').disabled = !running;
  $('btnReloadStream').disabled = !running || !streamId;
  $('dHint').textContent = booting
    ? '实例正在启动，等待系统就绪…'
    : (running
      ? ((state.wss && state.wss.ready)
        ? '点击「画面」进入实时投屏；下方控制栏可发送安卓按键与旋转屏幕'
        : '串流服务启动中…')
      : '实例尚未运行，点击「启动」后等待系统就绪');

  const warn = $('imgWarn');
  warn.classList.toggle('hidden', ready);
  if (!ready) {
    $('imgWarnText').textContent = cat && cat.built
      ? `镜像未下载：${it.image}。自编译镜像需先在 fnOS 主机本地导入。`
      : `镜像未下载：${it.image}。打开镜像仓库拉取后再启动。`;
  }

  document.querySelectorAll('#ctrlbar .ctrl-btn').forEach((b) => { b.disabled = !running; });

  const img = localImage(it.image);
  const metas = [
    ['分辨率', `${it.width}×${it.height}`],
    ['DPI / 帧率', `${it.dpi} / ${it.fps} fps`],
    ['渲染模式', it.angle ? 'ANGLE (Vulkan / Mali)' : (it.gpu === 'mali' ? 'Mali 硬件加速' : '软件渲染 (guest)')],
    ['假外设', it.fake ? 'WiFi / GPS / 蓝牙 / 蜂窝' : '未启用'],
    ['ADB 端口', String(it.port)],
    ['镜像状态', ready ? `已下载${img && img.size ? ' · ' + img.size : ''}` : '未下载'],
    ['数据目录', it.dataDir],
    ['容器状态', it.status || '—'],
  ];
  $('metaGrid').innerHTML = metas.map(([k, v]) =>
    `<div class="meta"><div class="k">${escapeHtml(k)}</div><div class="v">${escapeHtml(String(v))}</div></div>`).join('');
}

function closeStream() {
  streamId = null;
  if (streamTimer) { clearInterval(streamTimer); streamTimer = null; }
  const f = $('frame');
  f.classList.add('hidden');
  f.src = 'about:blank';
  $('screenIdle').classList.remove('hidden');
  $('screen').classList.remove('has-frame');
  $('streamLoading').classList.add('hidden');
  $('btnReloadStream').disabled = true;
  if ($('btnStream')) $('btnStream').textContent = '画面';
}

function watchStream(t0) {
  if (streamTimer) clearInterval(streamTimer);
  streamTimer = setInterval(() => {
    if (!streamId) { clearInterval(streamTimer); streamTimer = null; return; }
    let doc = null;
    try { doc = $('frame').contentDocument; } catch (e) { doc = null; }
    if (doc) {
      const v = doc.querySelector('video');
      const ready = (v && v.videoWidth > 0 && v.readyState >= 2) ||
        Array.from(doc.querySelectorAll('canvas')).some((c) => c.width > 320 && c.height > 320);
      if (ready) {
        $('streamLoading').classList.add('hidden');
        clearInterval(streamTimer);
        streamTimer = null;
        return;
      }
    }
    if (Date.now() - t0 > 90000) {
      $('streamLoading').innerHTML = '<span>画面连接超时，点「重载画面」重试</span>';
      clearInterval(streamTimer);
      streamTimer = null;
    }
  }, 1000);
}

function openStream() {
  const it = state && state.instances.find((i) => i.id === selected);
  if (!it) return;
  if (it.state !== 'running') { toast('实例未运行'); return; }
  if (currentTaskInst === it.id && currentTaskState === 'running' &&
    (currentTaskKind === 'start' || currentTaskKind === 'restart')) {
    toast('实例正在启动，等待系统就绪');
    return;
  }
  if (!state.wss || !state.wss.ready) { toast('串流服务还在启动，稍等几秒再试'); return; }
  let player = $('playerSel').value;
  if (player === 'webcodecs' && location.protocol !== 'https:') {
    player = 'mse';
    $('playerSel').value = player;
  }
  streamId = it.id;
  const udid = encodeURIComponent('127.0.0.1:' + it.port);
  const f = $('frame');
  f.src = `${BASE}/s/#!autoplay=1&udid=${udid}&player=${player}`;
  f.classList.remove('hidden');
  $('screenIdle').classList.add('hidden');
  $('screen').classList.add('has-frame');
  $('btnReloadStream').disabled = false;
  $('btnStream').textContent = '关闭画面';
  const loading = $('streamLoading');
  loading.innerHTML = '<span class="spin"></span><span>正在连接画面…</span>';
  loading.classList.remove('hidden');
  watchStream(Date.now());
}

async function sendKey(key) {
  if (!selected) return;
  try {
    const r = await req(`/instances/${selected}/key`, { method: 'POST', body: JSON.stringify({ key }) });
    if (!r.ok) toast('按键发送失败');
  } catch (e) { toast(e.message); }
}

async function rotate(mode) {
  if (!selected) return;
  try {
    await req(`/instances/${selected}/rotate`, { method: 'POST', body: JSON.stringify({ mode }) });
    toast(mode === 'portrait' ? '已切换为竖屏' : '已切换为横屏');
  } catch (e) { toast(e.message); }
}

async function copyAdb() {
  const text = $('dAdb').textContent;
  try {
    await navigator.clipboard.writeText(text);
    toast('已复制 ADB 命令');
  } catch {
    const ta = document.createElement('textarea');
    ta.value = text;
    document.body.appendChild(ta);
    ta.select();
    try { document.execCommand('copy'); toast('已复制 ADB 命令'); }
    catch { toast('复制失败：' + text); }
    ta.remove();
  }
}

const TASK_LABELS = { start: '启动', stop: '停止', pull: '拉取镜像', restart: '重启' };

function taskTitle(t) {
  if (t.kind === 'pull' && t.image) return `拉取镜像 ${t.image}`;
  return (t.label || TASK_LABELS[t.kind] || '任务');
}

function hideTask() {
  if (taskTimer) { clearTimeout(taskTimer); taskTimer = null; }
  currentTaskId = null;
  currentTaskKind = null;
  currentTaskInst = null;
  currentTaskState = null;
  $('taskBar').classList.add('hidden');
}

function renderTask(t, label) {
  currentTaskState = t.state;
  const failed = t.state === 'error';
  const done = t.state === 'done';
  const bar = $('taskBar');
  bar.classList.remove('hidden');
  bar.classList.toggle('error', failed);
  bar.classList.toggle('done', done);
  $('taskTitle').textContent = `${label || TASK_LABELS[t.kind] || '任务'}${t.kind === 'pull' && t.image ? ' · ' + t.image : ''}`;
  $('taskSpin').style.display = t.state === 'running' ? '' : 'none';
  if (failed) {
    $('taskStep').textContent = '失败：' + ((t.error && t.error.msg) || '未知错误');
  } else if (done) {
    $('taskStep').textContent = '已完成';
  } else {
    $('taskStep').textContent = t.step ? `当前步骤：${t.step}` : '处理中…';
  }
  const logs = (t.logs || []).slice(-8);
  $('taskLogs').textContent = logs.join('\n');
  $('taskLogs').classList.toggle('hidden', !logs.length);
}

async function runTask(taskId, label) {
  if (taskTimer) { clearTimeout(taskTimer); taskTimer = null; }
  currentTaskId = taskId;
  currentTaskState = 'running';
  const title = label || '任务';
  renderTask({ kind: '', state: 'running', step: '处理中…', logs: [] }, title);
  const started = Date.now();
  const tick = async () => {
    if (currentTaskId !== taskId) return;
    let t;
    try { t = await req('/tasks/' + taskId); }
    catch (e) { toast(e.message); hideTask(); return; }
    if (currentTaskId !== taskId) return;
    renderTask(t, title);
    if (t.state === 'done') {
      toast(`${title}完成`);
      refresh();
      if (selected) loadLogs();
      setTimeout(() => { if (currentTaskId === taskId) hideTask(); }, 2600);
      return;
    }
    if (t.state === 'error') {
      toast(`${title}失败：${t.error && t.error.msg}`);
      refresh();
      if (selected) loadLogs();
      return;
    }
    if (Date.now() - started > 350000) {
      toast('等待超时，请查看日志');
      return;
    }
    taskTimer = setTimeout(tick, 900);
  };
  tick();
}

async function action(id, kind) {
  try {
    const r = await req(`/instances/${id}/${kind}`, { method: 'POST' });
    if (r.task) {
      currentTaskKind = kind;
      currentTaskInst = id;
      runTask(r.task, kind === 'start' ? '启动' : kind === 'stop' ? '停止' : '重启');
    }
  } catch (e) { toast(e.message); }
}

async function loadLogs() {
  if (!selected) return;
  try {
    const r = await req(`/instances/${selected}/logs?tail=150`);
    $('logs').textContent = r.logs || '（无日志）';
  } catch (e) { $('logs').textContent = e.message; }
}

// ---------------------------------------------------------------- instance modal
function applyImageDefaults(forceName) {
  const ref = $('fImage').value;
  if (!ref || editing) return;
  const cat = catalogEntry(ref);
  $('fGpu').value = cat ? cat.gpu || 'guest' : inferGpu(ref);
  $('fAngle').checked = cat ? !!cat.angle : inferAngle(ref);
  $('fFake').checked = cat ? !!cat.fake : inferFake(ref);
  if (forceName && !$('fName').dataset.touched) {
    $('fName').value = cat ? (cat.label || ('Android ' + cat.android)) : ref;
  }
  const parts = [];
  if (cat && cat.tagline) parts.push(cat.tagline);
  if (cat && cat.angle) parts.push('ANGLE 模式会附加 --cap-drop=SYS_BOOT 与 use_memfd=false');
  if (cat && cat.built) parts.push('自编译镜像，适用于 RK3588 / Mali-G610');
  else if (cat) parts.push('官方 / 第三方镜像');
  $('mTip').textContent = parts.join(' · ');
}

function openModal(inst) {
  editing = inst || null;
  imageModalOpen = false;
  $('imageModal').classList.add('hidden');
  $('mTitle').textContent = inst ? '编辑实例' : '新建实例';
  const sel = $('fImage');
  sel.innerHTML = '';

  const refs = new Set((state ? state.images : []).map((i) => i.ref));
  const order = new Map((state ? state.catalog : []).map((c, idx) => [c.image, idx]));
  const local = [...refs].sort((a, b) =>
    ((order.get(a) !== undefined ? order.get(a) : 999) - (order.get(b) !== undefined ? order.get(b) : 999)) || a.localeCompare(b));

  if (!inst) {
    const gLocal = document.createElement('optgroup');
    gLocal.label = '本地已有（自编译优先）';
    for (const r of local) {
      const c = state.catalog.find((x) => x.image === r);
      const o = document.createElement('option');
      o.value = r;
      o.textContent = `${c ? (c.label || ('Android ' + c.android)) : r}${c && c.built ? ' · 自编译' : ''} — ${r}`;
      gLocal.appendChild(o);
    }
    const missing = (state ? state.catalog : []).filter((c) => !refs.has(c.image));
    const gMiss = document.createElement('optgroup');
    gMiss.label = '未下载（可在「镜像仓库」获取）';
    for (const c of missing) {
      const o = document.createElement('option');
      o.value = c.image;
      o.textContent = `${c.label || ('Android ' + c.android)}${c.built ? '（自编译，需本地导入）' : '（需拉取）'} — ${c.image}`;
      o.disabled = true;
      gMiss.appendChild(o);
    }
    if (local.length) sel.appendChild(gLocal);
    if (missing.length) sel.appendChild(gMiss);
    if (!local.length) {
      const o = document.createElement('option');
      o.textContent = '没有本地镜像，请先到「镜像仓库」拉取或导入';
      o.disabled = true;
      sel.appendChild(o);
    }
  } else {
    const o = document.createElement('option');
    o.value = inst.image;
    o.textContent = inst.image;
    sel.appendChild(o);
  }
  sel.disabled = !!inst;
  sel.onchange = () => applyImageDefaults(true);
  $('fName').oninput = () => { $('fName').dataset.touched = '1'; };

  if (!inst) {
    const preferred = (state ? state.catalog : []).find((c) => c.built && c.recommended && refs.has(c.image))
      || (state ? state.catalog : []).find((c) => c.built && refs.has(c.image))
      || (state ? state.catalog : []).find((c) => refs.has(c.image));
    if (preferred) sel.value = preferred.image;
    delete $('fName').dataset.touched;
    $('fName').value = '';
    $('fW').value = 1080;
    $('fH').value = 1920;
    $('fDpi').value = 320;
    $('fFps').value = 60;
    $('fPort').value = '';
    applyImageDefaults(true);
  } else {
    $('fName').value = inst.name;
    $('fW').value = inst.width;
    $('fH').value = inst.height;
    $('fDpi').value = inst.dpi;
    $('fFps').value = inst.fps;
    $('fPort').value = inst.port;
    $('fGpu').value = inst.gpu || 'guest';
    $('fAngle').checked = !!inst.angle;
    $('fFake').checked = !!inst.fake;
    $('mTip').textContent = '分辨率 / 端口 / 渲染 / 外设修改后，重启或重新启动实例会自动重建容器生效';
  }
  $('modal').classList.remove('hidden');
}

function closeModal() {
  $('modal').classList.add('hidden');
  editing = null;
}

async function saveModal() {
  const body = {
    image: $('fImage').value,
    name: $('fName').value.trim(),
    width: +$('fW').value, height: +$('fH').value,
    dpi: +$('fDpi').value, fps: +$('fFps').value,
    gpu: $('fGpu').value,
    angle: $('fAngle').checked,
    fake: $('fFake').checked,
  };
  if ($('fPort').value) body.port = +$('fPort').value;
  if (!body.image) { $('mTip').textContent = '请选择镜像'; return; }
  try {
    if (editing) {
      await req('/instances/' + editing.id, { method: 'PATCH', body: JSON.stringify(body) });
      toast('已保存，重启实例将按新配置重建容器');
      closeModal();
      refresh();
    } else {
      const r = await req('/instances', { method: 'POST', body: JSON.stringify(body) });
      selected = r.instance.id;
      toast('已创建，开始启动');
      closeModal();
      await refresh();
      action(r.instance.id, 'start');
    }
  } catch (e) { $('mTip').textContent = e.message; }
}

// ---------------------------------------------------------------- image repository
function openImages() {
  imageModalOpen = true;
  $('imageModal').classList.remove('hidden');
  $('imTip').textContent = '';
  renderImages();
  refresh();
}

function closeImages() {
  imageModalOpen = false;
  $('imageModal').classList.add('hidden');
}

function renderImages() {
  if (!state) return;
  const local = new Map(state.images.map((img) => [img.ref, img]));
  const used = new Set(state.instances.map((i) => i.image));
  const rows = [];

  for (const c of state.catalog) {
    const has = local.has(c.image);
    const meta = local.get(c.image);
    const label = c.label || ('Android ' + c.android);
    const badges = [
      c.built ? '<span class="badge built">自编译</span>' : '',
      c.recommended ? '<span class="badge rec">推荐</span>' : '',
      c.angle ? '<span class="badge angle">ANGLE</span>' : '',
      c.fake ? '<span class="badge fake">假外设</span>' : '',
      used.has(c.image) ? '<span class="badge inuse">已有实例</span>' : '',
    ].join('');
    let action;
    if (has) {
      action = `<span class="img-ok">已下载${meta && meta.size ? ' · ' + escapeHtml(meta.size) : ''}</span>` +
        `<button class="btn tiny ghost danger-text" data-remove="${escapeHtml(c.image)}"${used.has(c.image) ? ' disabled title="仍有实例使用"' : ''}>删除</button>`;
    } else if (c.built) {
      action = '<span class="img-note">需在 fnOS 本地导入</span>';
    } else {
      action = `<button class="btn tiny primary" data-pull="${escapeHtml(c.image)}">拉取</button>`;
    }
    rows.push(`<div class="img-row${has ? ' local' : ''}">
      <div class="img-main">
        <div class="img-title">${escapeHtml(label)} ${badges}</div>
        <div class="img-tagline">${escapeHtml(c.tagline || ('Android ' + c.android))}</div>
        <code class="img-ref">${escapeHtml(c.image)}</code>
      </div>
      <div class="img-action">${action}</div>
    </div>`);
  }

  const catSet = new Set(state.catalog.map((c) => c.image));
  const extras = state.images.filter((img) => !catSet.has(img.ref));
  if (extras.length) {
    rows.push('<div class="img-section">其它本地镜像</div>');
    for (const img of extras) {
      rows.push(`<div class="img-row local">
        <div class="img-main">
          <div class="img-title">${escapeHtml(img.ref)}</div>
          <div class="img-tagline">本地镜像 · ${escapeHtml(img.size || '—')}</div>
          <code class="img-ref">${escapeHtml(img.id || '')}</code>
        </div>
        <div class="img-action"><span class="img-ok">已下载</span><button class="btn tiny ghost danger-text" data-remove="${escapeHtml(img.ref)}"${used.has(img.ref) ? ' disabled title="仍有实例使用"' : ''}>删除</button></div>
      </div>`);
    }
  }

  $('imBody').innerHTML =
    `<div class="img-hint">仅保留自编译 ANGLE 镜像（Android 10–17，ANGLE Vulkan / Mali-G610）；当前本地共 ${state.images.length} 个 redroid 镜像。删除镜像前需先删除使用它的实例。</div>` +
    rows.join('');
}

async function pullImage(ref) {
  $('imTip').textContent = '开始拉取 ' + ref;
  try {
    const r = await req('/images/pull', { method: 'POST', body: JSON.stringify({ image: ref }) });
    if (r.task) runTask(r.task, '拉取镜像');
  } catch (e) {
    $('imTip').textContent = e.message;
    toast(e.message);
  }
}

async function removeImage(ref) {
  if (!window.confirm(`确定删除本地镜像？\n${ref}`)) return;
  try {
    await req('/images', { method: 'DELETE', body: JSON.stringify({ image: ref }) });
    toast('已删除镜像');
    refresh();
  } catch (e) {
    $('imTip').textContent = e.message;
    toast(e.message);
  }
}

// ---------------------------------------------------------------- bind
$('btnRefresh').onclick = refresh;
$('btnNew').onclick = () => openModal(null);
$('btnImages').onclick = openImages;
$('btnWarnImages').onclick = openImages;
$('btnEdit').onclick = () => { const it = state.instances.find((i) => i.id === selected); if (it) openModal(it); };
$('btnDelete').onclick = async () => {
  const it = state && state.instances.find((i) => i.id === selected);
  if (!it) return;
  if (!window.confirm(`确定删除实例「${it.name}」？\n容器会被强制删除，数据目录保留：${it.dataDir}`)) return;
  try {
    await req('/instances/' + it.id, { method: 'DELETE' });
    toast('实例已删除');
    closeStream();
    selected = null;
    await refresh();
  } catch (e) { toast(e.message); }
};
$('btnStart').onclick = () => action(selected, 'start');
$('btnStop').onclick = () => action(selected, 'stop');
$('btnStream').onclick = () => { if (streamId) closeStream(); else openStream(); };
$('playerSel').onchange = () => { if (streamId) openStream(); };
$('btnReloadStream').onclick = () => { if (selected) openStream(); };
$('btnLog').onclick = loadLogs;
$('btnCopyAdb').onclick = copyAdb;
$('mClose').onclick = closeModal;
$('mCancel').onclick = closeModal;
$('mSave').onclick = saveModal;
$('imClose').onclick = closeImages;
$('imDone').onclick = closeImages;
$('imRefresh').onclick = () => { $('imTip').textContent = ''; refresh(); };
$('taskClose').onclick = hideTask;

document.querySelectorAll('#ctrlbar .ctrl-btn').forEach((b) => {
  b.onclick = () => {
    if (b.dataset.key) sendKey(b.dataset.key);
    else if (b.dataset.rotate) rotate(b.dataset.rotate);
  };
});

$('imBody').onclick = (e) => {
  const pull = e.target.closest('[data-pull]');
  if (pull) { pullImage(pull.dataset.pull); return; }
  const rem = e.target.closest('[data-remove]');
  if (rem && !rem.disabled) removeImage(rem.dataset.remove);
};

$('chkSingle').onchange = async (e) => {
  try {
    await req('/settings', { method: 'PATCH', body: JSON.stringify({ singleInstance: e.target.checked }) });
    toast(e.target.checked ? '已开启单实例' : '已关闭单实例');
  } catch (err) { toast(err.message); e.target.checked = !e.target.checked; }
};
$('chkExpose').onchange = async (e) => {
  try {
    await req('/settings', { method: 'PATCH', body: JSON.stringify({ exposeWss: e.target.checked }) });
    toast(e.target.checked ? '已开放 8000（无密码，仅内网）' : '已关闭 8000 直连');
  } catch (err) { toast(err.message); e.target.checked = !e.target.checked; }
};

document.querySelectorAll('.presets button').forEach((b) => {
  b.onclick = () => { $('fW').value = b.dataset.w; $('fH').value = b.dataset.h; };
});
$('modal').addEventListener('click', (e) => { if (e.target.id === 'modal') closeModal(); });
$('imageModal').addEventListener('click', (e) => { if (e.target.id === 'imageModal') closeImages(); });
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') {
    if (!$('modal').classList.contains('hidden')) closeModal();
    else if (!$('imageModal').classList.contains('hidden')) closeImages();
  }
});

if (location.protocol !== 'https:') {
  const opt = document.querySelector('#playerSel option[value="webcodecs"]');
  if (opt) { opt.disabled = true; opt.textContent = 'WebCodecs (需 HTTPS)'; }
}
$('playerSel').value = 'mse';

refresh();
setInterval(() => {
  if (document.hidden) return;
  if (!$('modal').classList.contains('hidden')) return;
  refresh();
}, 5000);
setInterval(() => {
  if (document.hidden) return;
  if (selected) loadLogs();
}, 5000);
