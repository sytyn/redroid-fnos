#!/bin/bash

PORT="${TRIM_SERVICE_PORT:-5556}"

host="${HTTP_HOST:-}"
host="${host%%:*}"
if [ -z "$host" ]; then
  host="$(hostname -I 2>/dev/null | awk '{print $1}')"
fi
[ -n "$host" ] || host="NAS-IP"

running() {
  local p="$1" hex
  hex=$(printf '%04X' "$p")
  grep -qi ":${hex} " /proc/net/tcp /proc/net/tcp6 2>/dev/null
}

row() {
  local name="$1" port="$2" note="$3" st cls
  if running "$port"; then st="运行中"; cls="on"; else st="未启动"; cls="off"; fi
  printf '<tr><td class="n">%s</td><td class="p">%s</td><td><span class="dot %s"></span>%s</td><td class="m">%s</td></tr>\n' \
    "$name" "$port" "$cls" "$st" "$note"
}

rows=""
rows+="$(row "Redroid 主线 (Android 13)" 5556 "Mali GPU · 1920x1080")"
rows+="$(row "redroid12m (Android 12)" 5563 "Mali GPU · 1080x1920")"
rows+="$(row "redroid10 (Android 10)" 5570 "软件渲染")"
rows+="$(row "redroid15 (Android 15)" 5571 "软件渲染")"
rows+="$(row "redroid16 (Android 16)" 5572 "软件渲染")"

if running "$PORT"; then
  state="运行中"; cls="on"
else
  state="已停止"; cls="off"
fi

cat <<EOF
Content-Type: text/html; charset=utf-8
Cache-Control: no-store

<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Redroid 安卓</title>
<style>
  :root {
    --bg: #f6f7f9; --card: #fff; --fg: #1f2328; --muted: #6b7280;
    --line: #e5e7eb; --on: #16a34a; --off: #9ca3af; --accent: #16a34a;
  }
  @media (prefers-color-scheme: dark) {
    :root {
      --bg: #16181d; --card: #1e2128; --fg: #e6e8eb; --muted: #9aa3af;
      --line: #2c3038; --on: #22c55e; --off: #6b7280; --accent: #22c55e;
    }
  }
  * { box-sizing: border-box; }
  body {
    margin: 0; padding: 28px 20px 40px; background: var(--bg); color: var(--fg);
    font: 14px/1.6 system-ui, -apple-system, "Segoe UI", "PingFang SC", "Microsoft YaHei", sans-serif;
  }
  .wrap { max-width: 760px; margin: 0 auto; }
  header { display: flex; align-items: center; gap: 12px; margin-bottom: 20px; }
  .logo {
    width: 44px; height: 44px; border-radius: 12px; flex: 0 0 auto;
    background: linear-gradient(145deg, #3ddc84, #16a34a);
    display: grid; place-items: center;
  }
  .logo svg { width: 26px; height: 26px; }
  h1 { font-size: 19px; margin: 0; letter-spacing: .2px; }
  .sub { color: var(--muted); font-size: 12.5px; margin-top: 2px; }
  .card {
    background: var(--card); border: 1px solid var(--line); border-radius: 14px;
    padding: 18px 18px; margin-bottom: 14px;
  }
  .stat { display: flex; align-items: baseline; gap: 10px; flex-wrap: wrap; }
  .dot { display: inline-block; width: 8px; height: 8px; border-radius: 50%; margin-right: 6px; vertical-align: 1px; }
  .dot.on { background: var(--on); box-shadow: 0 0 0 4px color-mix(in srgb, var(--on) 18%, transparent); }
  .dot.off { background: var(--off); }
  .big { font-size: 26px; font-weight: 650; }
  code {
    font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    background: color-mix(in srgb, var(--fg) 7%, transparent);
    padding: 2px 6px; border-radius: 6px; font-size: 13px;
  }
  pre {
    margin: 8px 0 0; padding: 12px 14px; border-radius: 10px; overflow-x: auto;
    background: color-mix(in srgb, var(--fg) 6%, transparent);
    font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-size: 13px;
  }
  table { width: 100%; border-collapse: collapse; }
  th { text-align: left; font-weight: 600; color: var(--muted); font-size: 12px; padding: 0 8px 8px; }
  td { padding: 9px 8px; border-top: 1px solid var(--line); }
  td.n { font-weight: 550; }
  td.p { font-family: ui-monospace, Menlo, Consolas, monospace; color: var(--accent); width: 74px; }
  td.m { color: var(--muted); font-size: 12.5px; }
  .hint { color: var(--muted); font-size: 12.5px; margin-top: 10px; }
  .row-title { font-weight: 600; margin-bottom: 4px; }
</style>
</head>
<body>
<div class="wrap">
  <header>
    <div class="logo">
      <svg viewBox="0 0 24 24" fill="none" stroke="#0b2e18" stroke-width="1.9" stroke-linecap="round">
        <path d="M7 9a5 5 0 0 1 10 0v6a2 2 0 0 1-2 2H9a2 2 0 0 1-2-2z"/>
        <path d="M8.5 4.5 10 2.5M15.5 4.5 14 2.5"/>
        <circle cx="9.6" cy="9.2" r=".9" fill="#0b2e18" stroke="none"/>
        <circle cx="14.4" cy="9.2" r=".9" fill="#0b2e18" stroke="none"/>
      </svg>
    </div>
    <div>
      <h1>Redroid 安卓</h1>
      <div class="sub">fnOS 应用 · Android in Docker · ${host}</div>
    </div>
  </header>

  <div class="card">
    <div class="stat">
      <span class="big"><span class="dot ${cls}"></span>${state}</span>
      <span class="sub">主实例 ADB：<code>${host}:${PORT}</code></span>
    </div>
    <pre>adb connect ${host}:${PORT}
scrcpy -s ${host}:${PORT}</pre>
    <div class="hint">redroid 没有 Web 界面，用 ADB / scrcpy 连接。端口仅限内网使用。</div>
  </div>

  <div class="card">
    <div class="row-title">实例</div>
    <table>
      <thead><tr><th>实例</th><th>ADB 端口</th><th>状态</th><th>渲染</th></tr></thead>
      <tbody>
${rows}      </tbody>
    </table>
    <div class="hint">主实例随应用启动。另外 4 个默认不启动，SSH 执行：<br>
      <code>sudo TRIM_SERVICE_PORT=5556 docker compose -p redroid -f /path/to/redroid-app/target/docker/docker-compose.yaml --profile extra up -d redroid15</code><br>
      创建过之后，也可用 <code>sudo docker start redroid15</code> 启停。</div>
  </div>
</div>
</body>
</html>
EOF
