#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""A 股盘面快照：指数 + 涨跌家数广度 + 自选股 + 板块领涨领跌。
数据源：腾讯行情(qt.gtimg.cn, GBK) + 东财 push2。公开免费接口，无需密钥。
东财接口若本机网络被重置(ECONNRESET)，自动改经 F 桥(fnOS) 转发（需设置 FNOS_SSH_HOST）：
  ssh user@your-fnos-host "curl -s '<url>'"
用法: python market.py                 # 默认大盘+自选+板块
      python market.py 600519 002594   # 临时指定个股
"""
import json
import os
import subprocess
import sys
import time
import urllib.request

UA = {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64)",
      "Accept": "application/json, text/plain, */*",
      "Accept-Language": "zh-CN,zh;q=0.9",
      "Connection": "close"}

SSH_BRIDGE = ["ssh", "-o", "ConnectTimeout=5", "-o", "BatchMode=yes",
              os.environ.get("FNOS_SSH_HOST", "user@your-fnos-host")]

INDEXES = [("sh000001", "上证指数"), ("sz399001", "深证成指"), ("sz399006", "创业板指"),
           ("sh000688", "科创50"), ("sh000300", "沪深300")]
WATCH = ["sh600519", "sz300750", "sh601318", "sh600036", "sz000858"]
FIELDS = {"name": 1, "price": 3, "pct": 32, "high": 33, "low": 34, "amt_wan": 37}


def http_get(url, timeout=8):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def fetch(url, timeout=8):
    """直连优先；连接被重置则走 fnOS 上的 curl。"""
    try:
        return http_get(url, timeout)
    except Exception:
        pass
    r = subprocess.run(SSH_BRIDGE + ["curl", "-s", "--max-time", "8", url],
                       capture_output=True, timeout=20)
    return r.stdout


def quotes(codes):
    raw = fetch("http://qt.gtimg.cn/q=" + ",".join(codes)).decode("gbk", "ignore")
    out = {}
    for line in raw.strip().split("\n"):
        if "=" not in line:
            continue
        code = line.split("=", 1)[0].strip().split("_")[-1]
        f = line.split("=", 1)[1].strip().strip('"').split("~")
        if len(f) < 40:
            continue
        try:
            out[code] = {
                "name": f[FIELDS["name"]],
                "price": float(f[FIELDS["price"]]),
                "pct": float(f[FIELDS["pct"]]),
                "high": float(f[FIELDS["high"]] or 0),
                "low": float(f[FIELDS["low"]] or 0),
                "amount_yi": float(f[FIELDS["amt_wan"]] or 0) / 10000.0,
            }
        except (ValueError, IndexError):
            continue
    return out


def _js(b):
    try:
        return json.loads(b.decode("utf-8", "ignore"))
    except Exception:
        return None


def breadth():
    """全 A 涨跌家数：分页拉取本地统计，返回 (涨, 跌, 平) 或 None。"""
    fs = "m:0+t:6,m:0+t:80,m:1+t:2,m:1+t:23"
    up = down = flat = 0
    pn = 0
    total = None
    while True:
        pn += 1
        url = ("http://push2.eastmoney.com/api/qt/clist/get?pn=%d&pz=100&po=1&np=1"
               "&fltt=2&fs=%s&fields=f3" % (pn, fs))
        data = (_js(fetch(url, timeout=10)) or {}).get("data") or {}
        rows = data.get("diff") or []
        if not rows:
            if pn == 1:
                return None
            break
        total = data.get("total") or 0
        for r in rows:
            p = r.get("f3")
            if isinstance(p, (int, float)):
                if p > 0:
                    up += 1
                elif p < 0:
                    down += 1
                else:
                    flat += 1
            else:  # "-" 表示停牌
                flat += 1
        if pn * 100 >= total:
            break
    return up, down, flat


def sectors():
    url = ("http://push2.eastmoney.com/api/qt/clist/get?pn=1&pz=100&po=1&np=1"
           "&fltt=2&fs=m:90+t:2&fields=f3,f14")
    try:
        rows = _js(fetch(url))["data"]["diff"]
    except Exception:
        return [], []
    rows = [r for r in rows if isinstance(r.get("f3"), (int, float))]
    rows.sort(key=lambda r: r["f3"], reverse=True)
    return rows[:8], rows[-8:]


def main():
    watch = WATCH + [c for c in sys.argv[1:]]
    print(time.strftime("A 股快照  %Y-%m-%d %H:%M:%S"))
    print()
    print("── 指数 ────────────────────────────────")
    qi = quotes([c for c, _ in INDEXES])
    for c, _label in INDEXES:
        d = qi.get(c)
        if d:
            print(f"{d['name']:<6} {d['price']:>9.2f}  {d['pct']:+6.2f}%  成交 {d['amount_yi']:>8.0f} 亿")

    b = breadth()
    if b:
        up, down, flat = b
        rel = up / max(1, up + down) * 100
        mood = "偏暖" if rel >= 60 else ("中性" if rel >= 45 else "偏冷")
        print(f"\n── 广度: 涨 {up} / 跌 {down} / 平 {flat}   (上涨占比 {rel:.0f}% → {mood})")

    print("\n── 自选/指定个股 ───────────────────────")
    q = quotes(watch)
    for c in watch:
        d = q.get(c)
        if d:
            print(f"{c[2:]} {d['name']:<8} {d['price']:>9.2f}  {d['pct']:+6.2f}%  "
                  f"高{d['high']:>8.2f} 低{d['low']:>8.2f} 额{d['amount_yi']:>7.1f}亿")
        else:
            print(f"{c[2:]} 无数据（请用带市场前缀代码，如 sh600519 / 深市 002594）")

    top, bottom = sectors()
    if top:
        print("\n── 板块领涨 TOP8 ───────────────────────")
        for r in top:
            print(f"{r['f14']:<12} {r['f3']:+.2f}%")
        print("── 板块领跌 TOP8 ───────────────────────")
        for r in bottom:
            print(f"{r['f14']:<12} {r['f3']:+.2f}%")


if __name__ == "__main__":
    main()
