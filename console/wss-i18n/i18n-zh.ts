const DICT: Record<string, string> = {
    Power: '电源',
    'Volume up': '音量加',
    'Volume down': '音量减',
    Back: '返回',
    Home: '主页',
    Overview: '任务',
    'Take screenshot': '截图',
    'Fullscreen Mode': '全屏',
    'Capture keyboard': '键盘输入',
    More: '更多',
    'Send as keys': '发送按键',
    'Get clipboard': '读取剪贴板',
    'Set clipboard': '写入剪贴板',
    'Expand notifications': '展开通知栏',
    'Expand settings': '展开设置',
    'Collapse panels': '收起面板',
    'Rotate device': '旋转屏幕',
    'Change video settings': '画面设置',
    'Set screen power mode OFF': '熄屏',
    'Set screen power mode ON': '亮屏',
    'Mode OFF': '屏幕关闭',
    'Mode ON': '屏幕开启',
    'Show quality stats': '显示质量信息',
    Disconnect: '断开连接',
    'Bitrate:': '码率',
    'Max fps:': '最大帧率',
    'I-Frame Interval:': '关键帧间隔',
    'Max width:': '最大宽度',
    'Max height:': '最大高度',
    Fit: '适配',
    Reset: '重置',
    'Device list': '设备列表',
    'Configure stream': '串流设置',
    'proxy over adb': '经 ADB 代理',
    shell: '命令行',
    devtools: '开发者工具',
    'list files': '文件管理',
    Start: '开始',
    Cancel: '取消',
    Close: '关闭',
    Apply: '应用',
    Connect: '连接',
    'Waiting for device...': '等待设备…',
    Disconnected: '已断开',
    Stream: '串流',
    'Video settings': '画面设置',
};

const ATTRS = ['title', 'placeholder', 'aria-label'];

const PANEL_CSS = `
.more-box {
    position: absolute;
    right: var(--panel-width, 0);
    top: 8px;
    width: 320px;
    max-height: calc(100% - 16px);
    overflow-y: auto;
    padding: 14px 14px 16px;
    background: rgba(22, 24, 29, .96);
    border: 1px solid rgba(255, 255, 255, .09);
    border-radius: 14px;
    box-shadow: 0 18px 48px rgba(0, 0, 0, .5);
    color: #e7e9ec;
    font: 13px/1.55 system-ui, -apple-system, "PingFang SC", "Microsoft YaHei", sans-serif;
    z-index: 4;
}
.more-box > p:first-of-type {
    margin: 0 0 10px;
    font-weight: 600;
    color: #f3f4f6;
    letter-spacing: .2px;
}
.more-box label { color: #b6bec9; text-shadow: none; }
.more-box textarea {
    width: 100%;
    min-height: 54px;
    resize: vertical;
    padding: 8px 10px;
    border-radius: 9px;
    border: 1px solid rgba(255, 255, 255, .12);
    background: rgba(255, 255, 255, .05);
    color: #e7e9ec;
    font: inherit;
    outline: none;
}
.more-box textarea:focus { border-color: #22c55e; }
.more-box button {
    appearance: none;
    border: 1px solid rgba(255, 255, 255, .14);
    background: rgba(255, 255, 255, .07);
    color: #e7e9ec;
    padding: 6px 10px;
    border-radius: 8px;
    font: inherit;
    font-size: 12.5px;
    cursor: pointer;
    margin: 3px 3px 0 0;
    transition: background .15s, border-color .15s;
}
.more-box button:hover { background: rgba(255, 255, 255, .13); border-color: rgba(255, 255, 255, .24); }
.more-box input[type="text"], .more-box input:not([type]) {
    width: 96px;
    padding: 5px 8px;
    border-radius: 8px;
    border: 1px solid rgba(255, 255, 255, .12);
    background: rgba(255, 255, 255, .05);
    color: #e7e9ec;
    font: inherit;
    outline: none;
}
.more-box input:focus { border-color: #22c55e; }
.more-box .spoiler {
    border-top: 1px solid rgba(255, 255, 255, .08);
    margin-top: 10px;
    padding-top: 10px;
}
.more-box .spoiler > label {
    cursor: pointer;
    font-weight: 550;
    color: #dfe3e8;
    display: inline-block;
    margin-bottom: 2px;
}
.more-box .spoiler > label::before { color: #22c55e; }
.more-box .spoiler > input:checked ~ .box {
    display: grid;
    gap: 7px;
    padding: 10px 0 2px;
}
.more-box .spoiler .box > div {
    display: grid;
    grid-template-columns: 1fr auto;
    align-items: center;
    gap: 4px 10px;
}
.more-box .spoiler .box > div > label { grid-column: 1; }
.more-box .range-value {
    grid-column: 2;
    justify-self: end;
    color: #9fb3c8;
    font-variant-numeric: tabular-nums;
    font-size: 12px;
}
.more-box .spoiler .box > div > input[type="range"] {
    grid-column: 1 / -1;
    width: 100%;
    height: 4px;
    margin: 2px 0 6px;
    padding: 0;
    border: 0;
    background: transparent;
    accent-color: #22c55e;
    cursor: pointer;
}
`;

function translateValue(value: string): string | null {
    const normalized = value.replace(/\u00a0/g, ' ');
    const key = normalized.trim();
    const hit = DICT[key];
    if (!hit) {
        return null;
    }
    return normalized.replace(key, hit);
}

function walkText(root: Node): void {
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    let node: Node | null = walker.nextNode();
    while (node) {
        const next = walker.nextNode();
        const value = node.nodeValue;
        if (value && value.trim()) {
            const translated = translateValue(value);
            if (translated !== null) {
                node.nodeValue = translated;
            }
        }
        node = next;
    }
}

function walkAttributes(root: Node): void {
    if (!(root instanceof Element)) {
        if (!(root instanceof Document)) {
            return;
        }
    }
    const elements = root instanceof Element ? [root, ...Array.from(root.querySelectorAll('*'))] : Array.from(document.querySelectorAll('*'));
    for (const el of elements) {
        for (const attr of ATTRS) {
            const value = el.getAttribute(attr);
            if (!value) {
                continue;
            }
            const translated = translateValue(value);
            if (translated !== null) {
                el.setAttribute(attr, translated);
            }
        }
    }
}

function translateAll(root: Node): void {
    walkText(root);
    walkAttributes(root);
}

function install(): void {
    if (document.getElementById('fnos-zh-style')) {
        return;
    }
    const style = document.createElement('style');
    style.id = 'fnos-zh-style';
    style.textContent = PANEL_CSS;
    document.head.appendChild(style);

    translateAll(document.body);

    const observer = new MutationObserver((mutations) => {
        for (const m of mutations) {
            if (m.type === 'childList') {
                m.addedNodes.forEach((n) => translateAll(n));
            } else if (m.type === 'characterData') {
                const value = m.target.nodeValue;
                const translated = value ? translateValue(value) : null;
                if (translated !== null) {
                    m.target.nodeValue = translated;
                }
            } else if (m.type === 'attributes' && m.target instanceof Element) {
                const attr = m.attributeName || '';
                if (ATTRS.includes(attr)) {
                    const value = m.target.getAttribute(attr);
                    const translated = value ? translateValue(value) : null;
                    if (translated !== null) {
                        m.target.setAttribute(attr, translated);
                    }
                }
            }
        }
    });
    observer.observe(document.body, {
        childList: true,
        subtree: true,
        characterData: true,
        attributes: true,
        attributeFilter: ATTRS,
    });
}

if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', install);
} else {
    install();
}
