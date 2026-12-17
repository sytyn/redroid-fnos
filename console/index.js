'use strict';

const http = require('http');
const fs = require('fs');
const fsp = fs.promises;
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const net = require('net');
const { execFile, spawn } = require('child_process');

const PREFIX = '/app/redroid';
const APPDEST = process.env.TRIM_APPDEST || '/target';
const SOCK = process.env.SOCK || path.join(APPDEST, 'app.sock');
const DATA = process.env.DATA_DIR || '/data';
const CONF = path.join(DATA, 'console');
const INST_FILE = path.join(CONF, 'instances.json');
const SET_FILE = path.join(CONF, 'settings.json');
const PUBLIC = path.join(__dirname, 'public');
const ALLOW_NOAUTH = process.env.ALLOW_NOAUTH === '1';
const DOCKER = process.env.DOCKER_BIN || 'docker';

const ENV = Object.assign({}, process.env, {
  PATH: '/usr/local/bin:/usr/local/sbin:/usr/bin:/bin:/usr/sbin:/sbin',
});

const CATALOG = [
  // 最新自编译 ANGLE（Vulkan / Mali-G610）镜像矩阵：优先展示与推荐。
  { android: '17', label: 'Android 17 ANGLE 自编译', tagline: 'AOSP 17 · ANGLE Vulkan / Mali-G610 · 最新', image: 'redroid/redroid:17.0.0-angle', gpu: 'guest', angle: true, built: true, recommended: true, verified: true },
  { android: '16', label: 'Android 16 ANGLE 自编译', tagline: 'AOSP 16 · ANGLE Vulkan / Mali-G610', image: 'redroid/redroid:16.0.0-angle', gpu: 'guest', angle: true, built: true, verified: true },
  { android: '15', label: 'Android 15 ANGLE 自编译', tagline: 'AOSP 15 · ANGLE Vulkan / Mali-G610', image: 'redroid/redroid:15.0.0-angle', gpu: 'guest', angle: true, built: true, verified: true },
  { android: '14', label: 'Android 14 ANGLE 自编译', tagline: 'AOSP 14 · ANGLE Vulkan / Mali-G610', image: 'redroid/redroid:14.0.0-angle', gpu: 'guest', angle: true, built: true, verified: true },
  { android: '13', label: 'Android 13 ANGLE 自编译', tagline: 'AOSP 13 · ANGLE Vulkan / Mali-G610', image: 'redroid/redroid:13.0.0-angle', gpu: 'mali', angle: true, built: true, verified: true },
  { android: '12', label: 'Android 12 ANGLE 自编译', tagline: 'AOSP 12 · ANGLE Vulkan / Mali-G610', image: 'redroid/redroid:12.0.0-angle', gpu: 'mali', angle: true, built: true, verified: true },
  { android: '11', label: 'Android 11 ANGLE 自编译', tagline: 'AOSP 11 · ANGLE Vulkan / Mali-G610', image: 'redroid/redroid:11.0.0-angle', gpu: 'mali', angle: true, built: true, verified: true },
  { android: '10', label: 'Android 10 ANGLE 自编译', tagline: 'AOSP 10 · ANGLE Vulkan / Mali-G610 · 无 WiFi/蓝牙', image: 'redroid/redroid:10.0.0-angle', gpu: 'mali', angle: true, built: true, verified: true },
  // 旧路线：Mali 直出 + 假 WiFi/蓝牙（保留可选）。
  { android: '13', label: 'Android 13 自编译 (Mali+假 WiFi/蓝牙)', tagline: 'AOSP 13 · Mali 硬件加速 · 假 WiFi / 蓝牙', image: 'redroid/redroid:13.0.0-a-mali-fakewifi-bt', gpu: 'mali', fake: true, built: true, verified: true },
  { android: '12', label: 'Android 12 自编译 (Mali+假 WiFi/蓝牙)', tagline: 'AOSP 12 · Mali 硬件加速 · 假 WiFi / 蓝牙', image: 'redroid/redroid:12.0.0-a-mali-wifi-bt', gpu: 'mali', fake: true, built: true, verified: true },
  { android: '11', label: 'Android 11 自编译 (Mali+假 WiFi/蓝牙)', tagline: 'AOSP 11 · Mali 硬件加速 · 假 WiFi / 蓝牙', image: 'redroid/redroid:11.0.0-a-mali-wifi-bt', gpu: 'mali', fake: true, built: true, verified: true },
  { android: '8.1', label: 'Android 8.1', tagline: '官方 redroid 8.1（软件渲染）', image: 'redroid/redroid:8.1.0-latest', gpu: 'guest', verified: false },
  { android: '9', label: 'Android 9', tagline: '官方 redroid 9（软件渲染）', image: 'redroid/redroid:9.0.0-latest', gpu: 'guest', verified: false },
  { android: '10', label: 'Android 10', tagline: '官方 redroid 10（软件渲染）', image: 'redroid/redroid:10.0.0-latest', gpu: 'guest', verified: true },
  { android: '11', label: 'Android 11 官方', tagline: '官方 redroid 11（软件渲染）', image: 'redroid/redroid:11.0.0-latest', gpu: 'guest', verified: false },
  { android: '12', label: 'Android 12 官方', tagline: '官方 redroid 12（软件渲染）', image: 'redroid/redroid:12.0.0_64only-latest', gpu: 'guest', verified: true },
  { android: '12', label: 'Android 12 RK3588', tagline: '第三方 RK3588 Mali 镜像', image: 'iceblacktea/redroid-arm64:12.0.0-250116', gpu: 'mali', verified: true },
  { android: '13', label: 'Android 13 官方', tagline: '官方 redroid 13（软件渲染）', image: 'redroid/redroid:13.0.0-latest', gpu: 'guest', verified: false },
  { android: '13', label: 'Android 13 RK3588', tagline: '第三方 RK3588 / LineageOS 20 镜像', image: 'cnflysky/redroid-rk3588:lineage-20', gpu: 'mali', verified: true },
  { android: '14', label: 'Android 14', tagline: '官方 redroid 14（软件渲染）', image: 'redroid/redroid:14.0.0_64only-latest', gpu: 'guest', verified: true },
  { android: '15', label: 'Android 15', tagline: '官方 redroid 15（软件渲染）', image: 'redroid/redroid:15.0.0_64only-latest', gpu: 'guest', verified: true },
  { android: '16', label: 'Android 16', tagline: '官方 redroid 16（软件渲染）', image: 'redroid/redroid:16.0.0_64only-latest', gpu: 'guest', verified: true },
];

function catalogEntry(image) {
  return CATALOG.find((c) => c.image === image) || null;
}

function inferFake(image) {
  const c = catalogEntry(image);
  if (c) return !!c.fake;
  return /(?:a-mali|mali-wifi)/i.test(image);
}

function inferAngle(image) {
  const c = catalogEntry(image);
  if (c) return !!c.angle;
  return /-angle(?:-debug)?$/i.test(image);
}

// ---------------------------------------------------------------- utils
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function docker(args, timeout = 120000) {
  return new Promise((resolve) => {
    execFile(DOCKER, args, { env: ENV, timeout, maxBuffer: 16 * 1024 * 1024 },
      (err, stdout, stderr) => {
        resolve({ ok: !err, code: err ? (typeof err.code === 'number' ? err.code : 1) : 0, stdout: stdout || '', stderr: stderr || '' });
      });
  });
}

async function ensureDir(p) { await fsp.mkdir(p, { recursive: true }); }

async function readJson(file, fallback) {
  try { return JSON.parse(await fsp.readFile(file, 'utf8')); } catch { return fallback; }
}
async function writeJson(file, obj) {
  await ensureDir(path.dirname(file));
  const tmp = file + '.tmp';
  await fsp.writeFile(tmp, JSON.stringify(obj, null, 2));
  await fsp.rename(tmp, file);
}

// ---------------------------------------------------------------- state
let instances = [];
let settings = { singleInstance: true, exposeWss: false };

async function loadState() {
  await ensureDir(CONF);
  instances = await readJson(INST_FILE, null) || null;
  settings = Object.assign({ singleInstance: true, exposeWss: false }, await readJson(SET_FILE, {}));
  if (!instances) {
    const mk = (ver, port, gpu, label) => ({
      id: `android${ver}angle`, name: `Android ${ver} ANGLE 自编译`,
      image: `redroid/redroid:${ver}.0.0-angle`, gpu, angle: true, fake: false,
      width: 720, height: 1280, dpi: 320, fps: 60, port,
      dataDir: path.join(DATA, `android${ver}angle`), container: `redroid-android${ver}angle`,
    });
    instances = [
      mk('17', 5597, 'guest', 'Android 17 ANGLE'),
      mk('16', 5592, 'guest', 'Android 16 ANGLE'),
      mk('15', 5591, 'guest', 'Android 15 ANGLE'),
      mk('14', 5590, 'guest', 'Android 14 ANGLE'),
      mk('13', 5586, 'mali', 'Android 13 ANGLE'),
      mk('12', 5584, 'mali', 'Android 12 ANGLE'),
      mk('11', 5585, 'mali', 'Android 11 ANGLE'),
      mk('10', 5587, 'mali', 'Android 10 ANGLE'),
    ];
    await saveInstances();
  }
  let dirty = false;
  for (const i of instances) {
    if (!i.container) { i.container = 'redroid-' + i.id; dirty = true; }
    if (i.fake === undefined) { i.fake = inferFake(i.image); dirty = true; }
    if (i.angle === undefined) { i.angle = inferAngle(i.image); dirty = true; }
  }
  if (dirty) await saveInstances();
}

async function saveInstances() { await writeJson(INST_FILE, instances); }
async function saveSettings() { await writeJson(SET_FILE, settings); }

// ---------------------------------------------------------------- docker helpers
async function dockerContainers() {
  const r = await docker(['ps', '-a', '--format', '{{.Names}}\t{{.State}}\t{{.Status}}']);
  const map = {};
  if (r.ok) {
    for (const line of r.stdout.split('\n')) {
      if (!line.trim()) continue;
      const [name, state, status] = line.split('\t');
      map[name] = { state, status };
    }
  }
  return map;
}

async function imageExists(image) {
  const r = await docker(['image', 'inspect', image]);
  return r.ok;
}

async function dockerImages() {
  const r = await docker(['images', '--format', '{{.Repository}}:{{.Tag}}\t{{.Size}}\t{{.ID}}']);
  if (!r.ok) return [];
  return r.stdout.split('\n').filter((l) => l.trim()).map((l) => {
    const [ref, size, id] = l.split('\t');
    return { ref, size, id };
  }).filter((x) => !x.ref.startsWith('<none>'));
}

// 只认 redroid 系列镜像，排除构建镜像（node、redroid-console、hello-world、cuttlefish 等）
function isRedroidImage(ref) {
  const repo = ref.split(':')[0];
  if (!repo.includes('/')) return false;
  if (repo === 'redroid-console' || repo.startsWith('redroid-console/')) return false;
  if (/(^|\/)redroid(-|_|\/)/i.test(repo)) return true;
  return /(^|\/)redroid$/i.test(repo);
}

function freePort(from = 5556, to = 5699, used = []) {
  const taken = new Set(used);
  try {
    const tcp = fs.readFileSync('/proc/net/tcp', 'utf8').split('\n').slice(1);
    for (const line of tcp) {
      const p = line.trim().split(/\s+/);
      if (p[1]) taken.add(parseInt(p[1].split(':')[1], 16));
    }
  } catch { /* ignore */ }
  for (let p = from; p <= to; p++) if (!taken.has(p)) return p;
  return null;
}

// ---------------------------------------------------------------- tasks
const tasks = new Map();

function newTask(kind) {
  const t = { id: crypto.randomUUID(), kind, state: 'running', step: '', steps: [], logs: [], error: null, t0: Date.now() };
  tasks.set(t.id, t);
  if (tasks.size > 60) tasks.delete(tasks.keys().next().value);
  return t;
}
function step(t, name, msg) {
  t.step = name;
  t.steps.push({ name, msg: msg || '', ts: Date.now() });
  if (msg) t.logs.push(`[${new Date().toLocaleTimeString()}] ${msg}`);
}
function log(t, msg) { t.logs.push(`[${new Date().toLocaleTimeString()}] ${msg}`); }
function fail(t, code, msg) { t.state = 'error'; t.error = { code, msg }; t.logs.push(`[错误] ${msg}`); }

// ---------------------------------------------------------------- instance ops
const locks = new Map();
function withLock(key, fn) {
  const prev = locks.get(key) || Promise.resolve();
  const run = prev.then(fn, fn);
  locks.set(key, run.then(() => {}, () => {}));
  return run;
}

function findInst(id) { return instances.find((i) => i.id === id); }

function buildCreateArgs(inst) {
  const angle = inst.angle !== undefined ? !!inst.angle : inferAngle(inst.image);
  const args = ['create', '--name', inst.container, '--privileged',
    '-p', `${inst.port}:5555`, '-v', `${inst.dataDir}:/data`, '--restart', 'no'];
  if (angle) {
    // A17/A16 等 ANGLE 镜像从宿主共享内核启动，禁止容器触发宿主 sysrq 关机。
    args.push('--cap-drop=SYS_BOOT', '--security-opt', 'label=disable');
  }
  if (inst.gpu === 'mali') args.push('--device', '/dev/mali0:/dev/mali0');
  if (fs.existsSync('/dev/ashmem')) args.push('--device', '/dev/ashmem:/dev/ashmem');
  args.push(inst.image,
    'androidboot.redroid_gpu_mode=' + (inst.gpu === 'mali' ? 'mali' : 'guest'),
    'androidboot.redroid_width=' + inst.width,
    'androidboot.redroid_height=' + inst.height,
    'androidboot.redroid_dpi=' + inst.dpi,
    'androidboot.redroid_fps=' + inst.fps,
    // mali/ANGLE 模式走 dma_heap/ion，memfd 会让 bifrost gralloc 分配失败
    'androidboot.use_memfd=' + ((inst.gpu === 'mali' || angle) ? 'false' : 'true'),
    'androidboot.redroid_adbd_bind_eth0=0');
  if (inst.fake) {
    args.push(
      'androidboot.redroid_fake_gps=1',
      'androidboot.redroid_fake_wifi=1',
      'androidboot.redroid_fake_bt=1',
      'androidboot.redroid_fake_net=1');
  }
  args.push('ro.adb.secure=0');
  return args;
}

function setupFakeWifi(container) {
  return new Promise((resolve) => {
    execFile('/bin/sh', [path.join(__dirname, 'fake-wifi-setup.sh'), container],
      { env: ENV, timeout: 30000 }, (err, stdout, stderr) => {
        resolve({ ok: !err, out: ((stdout || '') + (stderr || '')).trim() });
      });
  });
}

async function stopContainer(name) {
  const c = await dockerContainers();
  if (!c[name] || c[name].state !== 'running') return;
  await docker(['exec', name, 'sync'], 15000);
  await docker(['stop', '-t', '20', name], 45000);
}

async function startInstance(id) {
  const inst = findInst(id);
  const t = newTask('start');
  if (!inst) { fail(t, 'NOT_FOUND', '实例不存在'); return t; }
  t.instId = id;

  withLock(id, async () => {
    try {
      step(t, 'image', '检查镜像 ' + inst.image);
      if (!await imageExists(inst.image)) {
        fail(t, 'IMAGE_MISSING', '镜像未下载：' + inst.image + '，请先到「镜像仓库」拉取');
        return;
      }

      if (settings.singleInstance) {
        const c = await dockerContainers();
        for (const other of instances) {
          if (other.id === id) continue;
          if (c[other.container] && c[other.container].state === 'running') {
            step(t, 'stop-others', '单实例模式：停止 ' + other.name);
            await stopContainer(other.container);
          }
        }
      }

      const c = await dockerContainers();
      step(t, 'create', '创建容器 ' + inst.container);
      await ensureDir(inst.dataDir);
      if (!c[inst.container]) {
        const r = await docker(buildCreateArgs(inst), 120000);
        if (!r.ok) { fail(t, 'CREATE_FAILED', (r.stderr || r.stdout).trim()); return; }
      } else if (c[inst.container].state === 'running') {
        log(t, '容器已在运行');
      }

      step(t, 'start', '启动容器');
      const r2 = await docker(['start', inst.container], 60000);
      if (!r2.ok) { fail(t, 'START_FAILED', (r2.stderr || r2.stdout).trim()); return; }

      await sleep(1500);
      const runState = await docker(['inspect', '-f', '{{.State.Running}}', inst.container]);
      if (runState.stdout.trim() !== 'true') {
        const lg = await docker(['logs', '--tail', '40', inst.container]);
        log(t, (lg.stdout + lg.stderr).slice(-4000) || '（容器无输出）');
        fail(t, 'CONTAINER_EXITED', '容器启动后立即退出，查看日志');
        return;
      }

      if (inst.fake) {
        step(t, 'wifi', '准备宿主机 wlan0');
        const w = await setupFakeWifi(inst.container);
        if (!w.ok) log(t, 'fake-wifi-setup 失败: ' + w.out);
        else log(t, w.out || 'wlan0 已就绪');
      }

      step(t, 'adb', '等待 ADB 连接');
      for (let i = 0; i < 150; i++) {
        const c1 = await docker(['exec', inst.container, 'getprop', 'sys.boot_completed'], 15000);
        if (c1.ok && c1.stdout.trim() === '1') {
          step(t, 'ready', '系统已启动');
          await adbConnect(inst.port);
          t.state = 'done';
          t.doneAt = Date.now();
          return;
        }
        await sleep(2000);
      }
      fail(t, 'BOOT_TIMEOUT', '300 秒内未完成启动，检查设备 logcat');
    } catch (e) {
      fail(t, 'EXCEPTION', String(e && e.message || e));
    }
  });

  return t;
}

async function stopInstance(id) {
  const inst = findInst(id);
  const t = newTask('stop');
  if (!inst) { fail(t, 'NOT_FOUND', '实例不存在'); return t; }
  withLock(id, async () => {
    step(t, 'stop', '停止 ' + inst.name);
    await stopContainer(inst.container);
    await adbDisconnect(inst.port);
    step(t, 'done', '已停止');
    t.state = 'done';
  });
  return t;
}

// ---------------------------------------------------------------- ws-scrcpy
const WSS_PORT = 18000;
const EXPOSE_PORT = 8000;
const WSS_NODE = '/opt/node16/node';
const WSS_DIR = '/wss';
let wssProc = null;
let exposeServer = null;

function applyExpose() {
  if (settings.exposeWss) {
    if (!exposeServer) {
      exposeServer = net.createServer((sock) => {
        const up = net.connect(WSS_PORT, '127.0.0.1');
        sock.on('error', () => up.destroy());
        up.on('error', () => sock.destroy());
        sock.pipe(up);
        up.pipe(sock);
      });
      exposeServer.on('error', (e) => {
        console.log('[expose] error ' + e.message);
        exposeServer = null;
      });
      exposeServer.listen(EXPOSE_PORT, '0.0.0.0', () => console.log('[expose] 8000 on'));
    }
  } else if (exposeServer) {
    exposeServer.close();
    exposeServer = null;
    console.log('[expose] 8000 off');
  }
}

function startWss() {
  if (wssProc) { try { wssProc.kill('SIGKILL'); } catch { /* ignore */ } }
  wssProc = spawn(WSS_NODE, [path.join(WSS_DIR, 'index.js')], {
    cwd: WSS_DIR,
    env: Object.assign({}, process.env, { WS_SCRCPY_CONFIG: path.join(WSS_DIR, 'config.yml') }),
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  const pipe = (d) => process.stdout.write('[wss] ' + d);
  wssProc.stdout.on('data', pipe);
  wssProc.stderr.on('data', pipe);
  wssProc.on('exit', (code) => {
    console.log('[wss] exited code=' + code);
    wssProc = null;
    setTimeout(startWss, 3000);
  });
}

function stripStream(url) {
  let rest = url;
  if (rest.startsWith(PREFIX)) rest = rest.slice(PREFIX.length);
  if (rest.startsWith('/s')) rest = rest.slice(2);
  return rest || '/';
}

function proxyHttp(req, res, upstreamPath) {
  const headers = Object.assign({}, req.headers, { host: '127.0.0.1:' + WSS_PORT });
  const up = http.request({ host: '127.0.0.1', port: WSS_PORT, method: req.method, path: upstreamPath, headers }, (r) => {
    res.writeHead(r.statusCode || 502, r.headers);
    r.pipe(res);
  });
  up.on('error', () => {
    if (!res.headersSent) res.writeHead(502, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('ws-scrcpy 尚未就绪，请稍后重试');
  });
  req.pipe(up);
}

function proxyUpgrade(req, socket, head) {
  const upstreamPath = stripStream(req.url);
  const up = net.connect(WSS_PORT, '127.0.0.1', () => {
    const lines = [req.method + ' ' + upstreamPath + ' HTTP/1.1'];
    for (let i = 0; i < req.rawHeaders.length; i += 2) {
      lines.push(req.rawHeaders[i] + ': ' + req.rawHeaders[i + 1]);
    }
    up.write(lines.join('\r\n') + '\r\n\r\n');
    if (head && head.length) up.write(head);
    up.pipe(socket);
    socket.pipe(up);
  });
  up.on('error', () => socket.destroy());
  socket.on('error', () => up.destroy());
}

function adbExec(args, timeout = 15000) {
  return new Promise((resolve) => {
    execFile('adb', args, { env: ENV, timeout }, (err, stdout, stderr) => {
      resolve({ ok: !err, stdout: stdout || '', stderr: stderr || '' });
    });
  });
}

async function adbConnect(port) {
  await adbExec(['connect', '127.0.0.1:' + port]);
}

async function adbDisconnect(port) {
  await adbExec(['disconnect', '127.0.0.1:' + port]);
}

function checkPort(port) {  return new Promise((resolve) => {
    const s = net.connect(port, '127.0.0.1');
    const done = (v) => { try { s.destroy(); } catch { /* ignore */ } resolve(v); };
    s.setTimeout(400);
    s.once('connect', () => done(true));
    s.once('timeout', () => done(false));
    s.once('error', () => done(false));
  });
}

// ---------------------------------------------------------------- http
function json(res, code, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(body);
}

function readBody(req, limit = 32 * 1024 * 1024) {
  return new Promise((resolve, reject) => {
    let size = 0; const chunks = [];
    req.on('data', (c) => {
      size += c.length;
      if (size > limit) { reject(new Error('body too large')); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'application/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.svg': 'image/svg+xml', '.png': 'image/png', '.ico': 'image/x-icon' };

async function serveStatic(res, urlPath) {
  let rel = urlPath === '/' ? '/index.html' : urlPath;
  const file = path.join(PUBLIC, path.normalize(rel).replace(/^(\.\.[/\\])+/, ''));
  if (!file.startsWith(PUBLIC)) { res.writeHead(403); return res.end('forbidden'); }
  try {
    const data = await fsp.readFile(file);
    res.writeHead(200, { 'Content-Type': MIME[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
    res.end(data);
  } catch {
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('404');
  }
}

function userOf(req) {
  return {
    uid: req.headers['x-trim-userid'] || null,
    isAdmin: req.headers['x-trim-isadmin'] === 'true',
    name: req.headers['x-trim-username'] || null,
  };
}

async function api(req, res, route, query) {
  const u = userOf(req);
  if (!u.uid && !ALLOW_NOAUTH) return json(res, 401, { error: 'UNAUTHENTICATED', msg: '请从飞牛桌面打开本应用' });

  const method = req.method;

  if (route === '/api/state' && method === 'GET') {
    const [c, allImgs] = await Promise.all([dockerContainers(), dockerImages()]);
    const imgs = allImgs.filter((i) => isRedroidImage(i.ref));
    const imageSet = new Set(imgs.map((i) => i.ref));
    const list = instances.map((i) => {
      const rt = c[i.container];
      return Object.assign({}, i, {
        state: rt ? (rt.state === 'running' ? 'running' : 'stopped') : 'missing',
        status: rt ? rt.status : '',
        imageReady: imageSet.has(i.image),
      });
    });
    return json(res, 200, {
      ok: true, user: u, settings, instances: list, catalog: CATALOG,
      system: systemInfo(), prefix: PREFIX, wss: { ready: await checkPort(WSS_PORT) },
      images: imgs,
    });
  }

  if (route === '/api/system' && method === 'GET') return json(res, 200, systemInfo());

  if (route === '/api/settings' && method === 'PATCH') {
    if (u.uid && !u.isAdmin) return json(res, 403, { error: 'FORBIDDEN' });
    const body = JSON.parse((await readBody(req)).toString('utf8') || '{}');
    if (typeof body.singleInstance === 'boolean') settings.singleInstance = body.singleInstance;
    if (typeof body.exposeWss === 'boolean') settings.exposeWss = body.exposeWss;
    await saveSettings();
    applyExpose();
    return json(res, 200, { ok: true, settings });
  }

  if (route === '/api/images/pull' && method === 'POST') {
    if (u.uid && !u.isAdmin) return json(res, 403, { error: 'FORBIDDEN' });
    let b;
    try { b = JSON.parse((await readBody(req)).toString('utf8') || '{}'); }
    catch { return json(res, 400, { error: 'BAD_REQUEST', msg: '请求格式错误' }); }
    const image = String(b.image || '').trim();
    if (!image) return json(res, 400, { error: 'BAD_REQUEST', msg: '缺少镜像名' });
    const entry = catalogEntry(image);
    if (!entry && !/^redroid\/redroid:[A-Za-z0-9._-]+$/.test(image)) {
      return json(res, 400, { error: 'BAD_IMAGE', msg: '仅支持拉取镜像目录内的镜像' });
    }
    if (entry && entry.built) {
      return json(res, 400, { error: 'BUILT_LOCAL', msg: '自编译镜像需在 fnOS 主机本地导入，无法在线拉取' });
    }
    for (const t of tasks.values()) {
      if (t.kind === 'pull' && t.image === image && t.state === 'running') {
        return json(res, 200, { ok: true, task: t.id, reused: true });
      }
    }
    const t = newTask('pull');
    t.image = image;
    withLock('image:' + image, async () => {
      try {
        step(t, 'pull', '拉取镜像 ' + image);
        const r = await docker(['pull', image], 20 * 60 * 1000);
        if (!r.ok) {
          fail(t, 'PULL_FAILED', ((r.stderr || r.stdout || '').trim().slice(-2000)) || 'docker pull 失败');
          return;
        }
        const last = ((r.stdout || '').trim().split('\n').pop() || '').trim();
        if (last) log(t, last);
        step(t, 'done', '镜像已下载');
        t.state = 'done';
        t.doneAt = Date.now();
      } catch (e) {
        fail(t, 'EXCEPTION', String(e && e.message || e));
      }
    });
    return json(res, 200, { ok: true, task: t.id });
  }

  if (route === '/api/images' && method === 'DELETE') {
    if (u.uid && !u.isAdmin) return json(res, 403, { error: 'FORBIDDEN' });
    let b;
    try { b = JSON.parse((await readBody(req)).toString('utf8') || '{}'); }
    catch { return json(res, 400, { error: 'BAD_REQUEST', msg: '请求格式错误' }); }
    const image = String(b.image || '').trim();
    if (!image) return json(res, 400, { error: 'BAD_REQUEST', msg: '缺少镜像名' });
    const usedBy = instances.filter((i) => i.image === image);
    if (usedBy.length) {
      return json(res, 409, { error: 'IMAGE_IN_USE', msg: '仍有实例使用该镜像：' + usedBy.map((i) => i.name).join('、') });
    }
    const r = await docker(['rmi', image], 120000);
    if (!r.ok) return json(res, 400, { error: 'REMOVE_FAILED', msg: ((r.stderr || r.stdout || '').trim().slice(-1000) || '删除镜像失败') });
    return json(res, 200, { ok: true });
  }

  if (route === '/api/instances' && method === 'POST') {
    if (u.uid && !u.isAdmin) return json(res, 403, { error: 'FORBIDDEN' });
    let b;
    try { b = JSON.parse((await readBody(req)).toString('utf8') || '{}'); }
    catch { return json(res, 400, { error: 'BAD_REQUEST', msg: '请求格式错误' }); }
    if (!b.image) return json(res, 400, { error: 'BAD_REQUEST', msg: '缺少镜像' });
    if (!await imageExists(b.image)) return json(res, 400, { error: 'IMAGE_MISSING', msg: '镜像未下载，请先到「镜像仓库」拉取' });
    const id = (b.id || 'a' + Date.now().toString(36)).replace(/[^a-z0-9_-]/gi, '');
    const usedPorts = instances.map((i) => i.port);
    let port;
    if (b.port) {
      port = +b.port;
      if (!Number.isInteger(port) || port < 1 || port > 65535) return json(res, 400, { error: 'BAD_PORT', msg: '端口无效' });
      if (usedPorts.includes(port)) return json(res, 409, { error: 'PORT_USED', msg: '端口已被其它实例占用' });
    } else {
      port = freePort(5556, 5699, usedPorts);
    }
    if (!port) return json(res, 400, { error: 'NO_PORT', msg: '没有空闲端口' });
    const entry = catalogEntry(b.image);
    const inst = {
      id, name: b.name || (entry ? entry.label : 'Android ' + id), image: b.image,
      gpu: b.gpu === 'mali' ? 'mali' : (b.gpu === 'guest' ? 'guest' : (entry ? entry.gpu : 'guest')),
      angle: b.angle !== undefined ? !!b.angle : inferAngle(b.image),
      fake: b.fake !== undefined ? !!b.fake : inferFake(b.image),
      width: +b.width || 1080, height: +b.height || 1920, dpi: +b.dpi || 320, fps: +b.fps || 30,
      port: +port, dataDir: b.dataDir || path.join(DATA, id), container: 'redroid-' + id,
    };
    instances.push(inst);
    await saveInstances();
    return json(res, 200, { ok: true, instance: inst });
  }

  let m;
  if ((m = route.match(/^\/api\/instances\/([\w-]+)$/))) {
    const inst = findInst(m[1]);
    if (!inst) return json(res, 404, { error: 'NOT_FOUND' });
    if (method === 'PATCH') {
      if (u.uid && !u.isAdmin) return json(res, 403, { error: 'FORBIDDEN' });
      let b;
      try { b = JSON.parse((await readBody(req)).toString('utf8') || '{}'); }
      catch { return json(res, 400, { error: 'BAD_REQUEST', msg: '请求格式错误' }); }
      if (b.port !== undefined) {
        const p = +b.port;
        if (!Number.isInteger(p) || p < 1 || p > 65535) return json(res, 400, { error: 'BAD_PORT', msg: '端口无效' });
        if (instances.some((i) => i.id !== inst.id && i.port === p)) return json(res, 409, { error: 'PORT_USED', msg: '端口已被其它实例占用' });
      }
      for (const k of ['name', 'width', 'height', 'dpi', 'fps', 'gpu', 'port', 'fake', 'angle']) {
        if (b[k] !== undefined) {
          if (k === 'name') inst.name = String(b[k]);
          else if (k === 'gpu') inst.gpu = b[k] === 'mali' ? 'mali' : 'guest';
          else if (k === 'fake' || k === 'angle') inst[k] = !!b[k];
          else inst[k] = +b[k];
        }
      }
      await saveInstances();
      return json(res, 200, { ok: true, instance: inst, note: '分辨率/端口/渲染/外设变更需重启容器生效' });
    }
    if (method === 'DELETE') {
      if (u.uid && !u.isAdmin) return json(res, 403, { error: 'FORBIDDEN' });
      await docker(['rm', '-f', inst.container]);
      instances = instances.filter((i) => i.id !== inst.id);
      await saveInstances();
      return json(res, 200, { ok: true });
    }
  }

  if ((m = route.match(/^\/api\/instances\/([\w-]+)\/(start|stop|restart)$/)) && method === 'POST') {
    if (u.uid && !u.isAdmin) return json(res, 403, { error: 'FORBIDDEN' });
    const inst = findInst(m[1]);
    if (!inst) return json(res, 404, { error: 'NOT_FOUND' });
    if (m[2] === 'stop') return json(res, 200, { task: (await stopInstance(inst.id)).id });
    if (m[2] === 'restart') {
      await stopContainer(inst.container);
      return json(res, 200, { task: (await startInstance(inst.id)).id });
    }
    return json(res, 200, { task: (await startInstance(inst.id)).id });
  }

  if ((m = route.match(/^\/api\/instances\/([\w-]+)\/(key|rotate)$/)) && method === 'POST') {
    if (u.uid && !u.isAdmin) return json(res, 403, { error: 'FORBIDDEN' });
    const inst = findInst(m[1]);
    if (!inst) return json(res, 404, { error: 'NOT_FOUND' });
    const body = JSON.parse((await readBody(req)).toString('utf8') || '{}');
    const dev = '127.0.0.1:' + inst.port;
    if (m[2] === 'key') {
      const codes = { back: 4, home: 3, recents: 187, power: 26, volup: 24, voldown: 25, menu: 82, wake: 224, sleep: 223 };
      const code = codes[body.key] !== undefined ? codes[body.key] : parseInt(body.key, 10);
      if (!code) return json(res, 400, { error: 'BAD_KEY' });
      await adbConnect(inst.port);
      const r = await adbExec(['-s', dev, 'shell', 'input', 'keyevent', String(code)], 20000);
      return json(res, 200, { ok: r.ok, out: (r.stdout + r.stderr).trim() });
    }
    await adbConnect(inst.port);
    let next = 1;
    if (body.mode === 'toggle') {
      const cur = await adbExec(['-s', dev, 'shell', 'settings', 'get', 'system', 'user_rotation'], 15000);
      next = (cur.stdout || '').trim() === '1' ? 0 : 1;
    } else if (body.mode === 'portrait') {
      next = 0;
    } else if (body.mode === 'landscape') {
      next = 1;
    }
    await adbExec(['-s', dev, 'shell', 'settings', 'put', 'system', 'accelerometer_rotation', '0'], 15000);
    const r = await adbExec(['-s', dev, 'shell', 'settings', 'put', 'system', 'user_rotation', String(next)], 15000);
    return json(res, 200, { ok: r.ok, rotation: next });
  }

  if ((m = route.match(/^\/api\/tasks\/([\w-]+)$/)) && method === 'GET') {
    const t = tasks.get(m[1]);
    if (!t) return json(res, 404, { error: 'NOT_FOUND' });
    return json(res, 200, { id: t.id, kind: t.kind, image: t.image, state: t.state, step: t.step, steps: t.steps, logs: t.logs, error: t.error });
  }

  if ((m = route.match(/^\/api\/instances\/([\w-]+)\/logs$/)) && method === 'GET') {
    const inst = findInst(m[1]);
    if (!inst) return json(res, 404, { error: 'NOT_FOUND' });
    const tail = String(query.get('tail') || 200);
    const c = await dockerContainers();
    const rt = c[inst.container];
    if (!rt) return json(res, 200, { ok: true, logs: '容器尚未创建，启动实例后这里会显示设备日志。' });
    if (rt.state !== 'running') {
      const r = await docker(['logs', '--tail', tail, inst.container]);
      const out = (r.stdout + r.stderr).trim();
      return json(res, 200, { ok: true, logs: out || `容器已停止（${rt.status}）` });
    }
    await adbConnect(inst.port);
    const lg = await adbExec(['-s', '127.0.0.1:' + inst.port, 'logcat', '-d', '-t', tail], 25000);
    if (lg.ok && lg.stdout.trim()) return json(res, 200, { ok: true, logs: lg.stdout.slice(-24000) });
    const r = await docker(['logs', '--tail', tail, inst.container]);
    return json(res, 200, { ok: true, logs: (r.stdout + r.stderr).trim() || '（暂无日志）' });
  }

  return json(res, 404, { error: 'NOT_FOUND', route });
}

function systemInfo() {
  let free = 0, total = 0;
  try { const s = fs.statfsSync(DATA); free = s.bavail * s.bsize; total = s.blocks * s.bsize; } catch { /* ignore */ }
  return {
    memTotal: os.totalmem(), memFree: os.freemem(),
    diskTotal: total, diskFree: free,
    mali: fs.existsSync('/dev/mali0'),
    arch: os.arch(), cpus: os.cpus().length,
  };
}

// ---------------------------------------------------------------- server
(async () => {
  await loadState();
  await ensureDir(CONF);
  try { fs.unlinkSync(SOCK); } catch { /* ignore */ }

  const bootContainers = await dockerContainers();
  for (const i of instances) {
    if (bootContainers[i.container] && bootContainers[i.container].state === 'running') {
      adbConnect(i.port);
    }
  }
  applyExpose();

  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url, 'http://x');
      let p = url.pathname;
      if (p.startsWith(PREFIX)) p = p.slice(PREFIX.length) || '/';
      console.log(new Date().toISOString(), req.method, req.url, 'uid=' + (req.headers['x-trim-userid'] || '-'));

      if (p.startsWith('/api/')) return await api(req, res, p, url.searchParams);
      if (p === '/s' || p.startsWith('/s/')) return proxyHttp(req, res, stripStream(req.url));
      return await serveStatic(res, p);
    } catch (e) {
      json(res, 500, { error: 'INTERNAL', msg: String(e && e.message || e) });
    }
  });

  server.on('upgrade', proxyUpgrade);

  async function stopAllInstances() {
    const c = await dockerContainers();
    const running = instances.filter((i) => c[i.container] && c[i.container].state === 'running');
    await Promise.all(running.map((i) => stopContainer(i.container)));
  }

  process.on('SIGTERM', async () => {
    if (wssProc) { try { wssProc.kill('SIGKILL'); } catch { /* ignore */ } }
    try { await stopAllInstances(); } catch { /* ignore */ }
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(0), 28000);
  });
  process.on('SIGINT', () => process.emit('SIGTERM'));

  server.listen(SOCK, () => {
    console.log('listening on', SOCK);
    try { fs.chmodSync(SOCK, 0o660); } catch { /* ignore */ }
    setTimeout(startWss, 500);
  });
})();
