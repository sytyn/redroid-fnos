# fnOS 应用与网关

## 应用身份

| 字段 | 值 |
|---|---|
| appname | `redroid` |
| 显示名 | Redroid 安卓 |
| 平台 | arm |
| 入口 | 统一网关 `/app/redroid`，socket `app.sock` |
| 权限 | `config/privilege`：`run-as: root`（cmd/main 需要调用 docker） |

## 目录结构

```
app/
├─ manifest                 版本、入口、端口
├─ config/
│  ├─ privilege             run-as root
│  └─ resource              data-share: redroid（挂到 /path/to/redroid-data）
├─ cmd/main                 start / stop / status，负责 docker run 控制台容器
├─ app/ui/config            网关入口（gatewayPrefix / gatewaySocket）
├─ app/ui/images/           图标
└─ ICON*.PNG
```

## 为什么不是 docker-project

最初按官方 Docker 模板做 compose，但 fnOS 安装阶段会初始化 compose：它尝试解析/拉取 compose 里的镜像，而 `redroid-console:1` 是本地镜像，拉不到 → `APP_INSTALL_FAILED_INIT_DOCKER_EXCEPTION`。

改成**原生应用**：`cmd/main` 用 `docker run` 启动控制台容器，完全绕开 compose 初始化。

```bash
# cmd/main 核心
docker run -d --name redroid-console --network host --stop-timeout 30 \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v /usr/bin/docker:/usr/local/bin/docker:ro \
  -v "$TARGET":/target -v /path/to/redroid-data:/data \
  --device /dev/mali0:/dev/mali0 \
  -e TRIM_APPDEST=/target -e DATA_DIR=/data \
  redroid-console:1
```

`$TARGET` 是 `${TRIM_APPDEST:-/path/to/redroid-app/target}`，Socket 必须写在这里。

## 网关入口

`app/ui/config`：

```json
{
  ".url": {
    "redroid.main": {
      "title": "Redroid 安卓",
      "icon": "images/icon_{0}.png",
      "type": "iframe",
      "url": "/app/redroid/",
      "gatewayPrefix": "/app/redroid",
      "gatewaySocket": "app.sock",
      "allUsers": true
    }
  }
}
```

网关事实（实测）：

- nginx：`location /app/` → `unix:/var/run/trim_http_cgi.socket`，带 `Upgrade`，`proxy_read_timeout 300s`
- 前缀不剥，服务端自己处理
- 转发头：`X-Trim-Userid` / `X-Trim-Isadmin` / `X-Trim-Username`
- 请求体大小基本不限（`client_max_body_size 1000000g`），但会被缓冲

## 安装

```bash
fnpack build --nosign                       # 必须 --nosign（否则需要开发者证书）
sudo appcenter-cli install-fpk redroid.fpk -v 1
sudo appcenter-cli start redroid
```

注意：

- `appcenter-cli install-fpk` 对已安装应用**不会升级**，需要应用中心手动安装，或直接覆盖已安装文件。
- 卸载会保留 `@appshare` 共享目录数据，但会删除应用目录。
- 卸载会 **untag 应用关联的镜像**（可能把 `redroid-console:1` 变成 dangling），重装前需要重新 `docker tag` 或重新构建。
- 桌面入口在安装时写入 PostgreSQL（`appcenter` 库 `app_service` 表），改文件不会更新入口。
