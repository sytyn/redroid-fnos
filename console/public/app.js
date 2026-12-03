'use strict';

const BASE = location.pathname.replace(/\/index\.html$/, '').replace(/\/+$/, '');
const API = BASE + '/api';

let state = null;
let selected = null;
let editing = null;
let streamId = null;
let streamTimer = null;
let polling = null;

const $ = (id) => document.getElementById(id);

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

const STATE_TEXT = { running: '运行中', stopped: '已停止', missing: '未创建' };

async function refresh() {
  try {
    state = await req('/state');
  } catch (e) {
    $('sysline').textContent = '控制台不可用：' + e.message;
    return;
  }
  $('sysline').textContent =
    `${state.system.arch} · ${state.system.cpus} 核 · 内存 ${fmtBytes(state.system.memFree)} / ${fmtBytes(state.system.memTotal)}` +
    ` · 磁盘 ${fmtBytes(state.system.diskFree)} / ${fmtBytes(state.system.diskTotal)}` +
    (state.system.mali ? ' · Mali' : '');

  $('chkSingle').checked = !!state.settings.singleInstance;
  $('chkExpose').checked = !!state.settings.exposeWss;

  const list = $('list');
  list.innerHTML = '';
  for (const it of state.instances) {
    const el = document.createElement('div');
    el.className = 'item' + (selected === it.id ? ' active' : '');
    el.innerHTML = `
      <span class="dot ${it.state}"></span>
      <div class="item-main">
        <div class="item-name"></div>
        <div class="item-meta"></div>
      </div>`;
    el.querySelector('.item-name').textContent = it.name;
    el.querySelector('.item-meta').textContent =
      `${it.width}×${it.height} · ${it.gpu} · :${it.port}`;
    el.onclick = () => select(it.id);
    list.appendChild(el);
  }
  $('sideFoot').textContent = `${state.instances.length} 个实例 · ${state.images.length} 个本地镜像`;

  if (selected && !state.instances.find((i) => i.id === selected)) selected = null;
  renderDetail();
}

function select(id) {
  selected = id;
  refresh();
  loadLogs();
}

function renderDetail() {
  const it = state && state.instances.find((i) => i.id === selected);
  $('empty').classList.toggle('hidden', !!it);
  $('detail').classList.toggle('hidden', !it);
  if (!it) return;

  $('dName').textContent = it.name;
  $('dImage').textContent = it.image;
  const pill = $('dState');
  pill.textContent = STATE_TEXT[it.state] || it.state;
  pill.className = 'pill ' + it.state;
  $('dAdb').textContent = `adb connect ${location.hostname}:${it.port}`;

  $('btnStart').disabled = it.state === 'running';
  $('btnStop').disabled = it.state !== 'running';
  $('btnStream').disabled = !(it.state === 'running' && state.wss && state.wss.ready);
  $('dHint').textContent = (state.wss && state.wss.ready)
    ? '点击「画面」直接进入投屏；下方可切换解码器和 adb 按键'
    : '串流服务启动中…';
  if (streamId && streamId !== it.id) closeStream();

  const running = it.state === 'running';
  $('playerSel').disabled = !running;
  $('btnReloadStream').disabled = !running || !streamId;

  const metas = [
    ['分辨率', `${it.width}×${it.height}`],
    ['DPI / FPS', `${it.dpi} / ${it.fps}`],
    ['渲染', it.gpu === 'mali' ? 'Mali' : '软件'],
    ['端口', it.port],
    ['数据目录', it.dataDir],
    ['状态', it.status || '—'],
  ];
  $('metaGrid').innerHTML = metas.map(([k, v]) =>
    `<div class="meta"><div class="k">${k}</div><div class="v">${escapeHtml(String(v))}</div></div>`).join('');

  $('screen').classList.toggle('streaming', false);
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
      $('streamLoading').innerHTML = '<span>画面连接超时，点「重载」重试</span>';
      clearInterval(streamTimer);
      streamTimer = null;
    }
  }, 1000);
}

function openStream() {
  const it = state && state.instances.find((i) => i.id === selected);
  if (!it) return;
  if (it.state !== 'running') { toast('实例未运行'); return; }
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
  const loading = $('streamLoading');
  loading.innerHTML = '<span class="spin"></span><span>正在连接画面…</span>';
  loading.classList.remove('hidden');
  watchStream(Date.now());
}

function escapeHtml(s) {
  return s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

async function runTask(taskId, label) {
  const started = Date.now();
  while (true) {
    let t;
    try { t = await req('/tasks/' + taskId); } catch (e) { toast(e.message); return; }
    if (t.step) $('sysline').textContent = `${label}：${t.step}`;
    if (t.state === 'done') { toast(`${label}完成`); break; }
    if (t.state === 'error') { toast(`${label}失败：${t.error && t.error.msg}`); break; }
    if (Date.now() - started > 180000) { toast('等待超时，请查看日志'); break; }
    await new Promise((r) => setTimeout(r, 900));
  }
  refresh();
  loadLogs();
}

async function action(id, kind) {
  try {
    const r = await req(`/instances/${id}/${kind}`, { method: 'POST' });
    if (r.task) runTask(r.task, kind === 'start' ? '启动' : kind === 'stop' ? '停止' : '重启');
  } catch (e) { toast(e.message); }
}

async function loadLogs() {
  if (!selected) return;
  try {
    const r = await req(`/instances/${selected}/logs?tail=150`);
    $('logs').textContent = r.logs || '（无日志）';
  } catch (e) { $('logs').textContent = e.message; }
}

// ---------------------------------------------------------------- modal
function openModal(inst) {
  editing = inst || null;
  $('mTitle').textContent = inst ? '编辑实例' : '新建实例';
  const sel = $('fImage');
  sel.innerHTML = '';

  const refs = new Set();
  for (const img of (state ? state.images : [])) { refs.add(img.ref); }
  const local = [...refs].sort();
  if (!inst) {
    const missing = (state ? state.catalog : []).filter((c) => !refs.has(c.image));
    const gLocal = document.createElement('optgroup'); gLocal.label = '本地已有';
    for (const r of local) { const o = document.createElement('option'); o.value = r; o.textContent = r; gLocal.appendChild(o); }
    const gMiss = document.createElement('optgroup'); gMiss.label = '未下载（去「镜像仓库」拉取）';
    for (const c of missing) { const o = document.createElement('option'); o.value = c.image; o.textContent = `${c.image}（Android ${c.android}）`; o.disabled = true; gMiss.appendChild(o); }
    sel.appendChild(gLocal); sel.appendChild(gMiss);
    if (!local.length) {
      const o = document.createElement('option'); o.textContent = '没有本地镜像，请先拉取'; o.disabled = true; sel.appendChild(o);
    }
  } else {
    const o = document.createElement('option'); o.value = inst.image; o.textContent = inst.image; sel.appendChild(o);
  }
  sel.disabled = !!inst;

  $('fName').value = inst ? inst.name : '';
  $('fW').value = inst ? inst.width : 1080;
  $('fH').value = inst ? inst.height : 1920;
  $('fDpi').value = inst ? inst.dpi : 320;
  $('fFps').value = inst ? inst.fps : 30;
  $('fPort').value = inst ? inst.port : '';
  $('fGpu').value = inst ? inst.gpu : 'guest';
  $('mTip').textContent = inst ? '分辨率 / 端口修改后需要重启实例生效' : '';
  $('modal').classList.remove('hidden');
}

function closeModal() { $('modal').classList.add('hidden'); editing = null; }

async function saveModal() {
  const body = {
    image: $('fImage').value,
    name: $('fName').value.trim(),
    width: +$('fW').value, height: +$('fH').value,
    dpi: +$('fDpi').value, fps: +$('fFps').value,
    gpu: $('fGpu').value,
  };
  if ($('fPort').value) body.port = +$('fPort').value;
  if (!body.image) { $('mTip').textContent = '请选择镜像'; return; }
  try {
    if (editing) {
      await req('/instances/' + editing.id, { method: 'PATCH', body: JSON.stringify(body) });
      toast('已保存，重启后生效');
    } else {
      const r = await req('/instances', { method: 'POST', body: JSON.stringify(body) });
      selected = r.instance.id;
      toast('已创建');
      await refresh();
      action(r.instance.id, 'start');
    }
    closeModal();
    refresh();
  } catch (e) { $('mTip').textContent = e.message; }
}

// ---------------------------------------------------------------- bind
$('btnRefresh').onclick = refresh;
$('btnNew').onclick = () => openModal(null);
$('btnEdit').onclick = () => { const it = state.instances.find((i) => i.id === selected); if (it) openModal(it); };
$('btnStart').onclick = () => action(selected, 'start');
$('btnStop').onclick = () => action(selected, 'stop');
$('btnStream').onclick = () => { if (streamId) closeStream(); else openStream(); };
$('playerSel').onchange = () => { if (streamId) openStream(); };
$('btnReloadStream').onclick = () => { if (selected) openStream(); };
$('btnLog').onclick = loadLogs;
$('mClose').onclick = closeModal;
$('mCancel').onclick = closeModal;
$('mSave').onclick = saveModal;
$('chkSingle').onchange = async (e) => {
  try { await req('/settings', { method: 'PATCH', body: JSON.stringify({ singleInstance: e.target.checked }) }); toast(e.target.checked ? '已开启单实例' : '已关闭单实例'); }
  catch (err) { toast(err.message); }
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

if (location.protocol !== 'https:') {
  const opt = document.querySelector('#playerSel option[value="webcodecs"]');
  if (opt) { opt.disabled = true; opt.textContent = 'WebCodecs (需 HTTPS)'; }
}
$('playerSel').value = 'mse';

refresh();
setInterval(() => { if (!$('modal').classList.contains('hidden')) return; refresh(); }, 4000);
setInterval(() => { if (selected) loadLogs(); }, 5000);
