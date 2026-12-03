# 从旧系统迁移到 fnOS

旧环境：Orange Pi 5 Plus，Armbian（eMMC 233G），Docker 里跑 5 个 redroid 实例，数据在 `/home/<user>/redroid-data/*`。

## 1. 备份旧机器

脚本：`tools/backup-redroid.sh`（在旧机器 root 执行）

```bash
sudo -i
bash backup-redroid.sh            # 默认输出 /path/to/redroid-backup-<时间>
# 或指定目录
DEST=/mnt/backup/redroid-bak bash backup-redroid.sh
```

产出：

```
redroid-backup-*/
├─ images/         docker save 的镜像
├─ containers/     每个容器的 inspect + 自动生成的 docker run 命令
├─ volumes/        /data 打包（--numeric-owner）
├─ files/          daemon.json / modprobe / crontab / compose
├─ meta/           主机、磁盘、网络清单
└─ SHA256SUMS
```

校验并**异地保存**：

```bash
sha256sum -c SHA256SUMS
rsync -avP ./ user@另一台机器:/path/
```

## 2. 记录硬件信息

`lsblk -o NAME,SIZE,SERIAL,MODEL`、`ip -br a`、`cat /proc/mdstat`、BIOS 启动模式、Secure Boot 状态。

## 3. 安装 fnOS

1. 官方 ARM 镜像：<https://fnnas.com/download-arm>，选「香橙派 Orangepi 5 Plus」，版本 1.2.1011。
2. 直连 403，用迅雷镜像：
   `http://thunder.liveupdate.fnnas.com:8080/arm/image/1.2.1011/orangepi-5-plus/fnos_Mainland-PE_arm_1.2.1011_orangepi-5-plus_3132.img.gz`
   MD5 `ef054e2f46840c7ab43efa559eedf38c`。
3. 本机是 eMMC：Windows + RKDevTool 3.37 + `rk3588/MiniLoaderAll.bin`，Maskrom 线刷。
4. 初始化后：开 SSH、用 NVMe 建存储空间、应用中心装 Docker。

> eMMC 233G 做系统盘，1TB NVMe 做数据盘。

## 4. 恢复镜像与数据

```bash
cd /path/to/redroid-backup/redroid-backup
sha256sum -c SHA256SUMS
for f in images/*.tar; do sudo docker load -i "$f"; done

sudo mkdir -p /path/to/redroid-data
sudo tar --numeric-owner -l -xpf volumes/redroid__data.tar -C /path/to/redroid-data   # 解出 cnflysky/
sudo mv /path/to/redroid-data/cnflysky /path/to/redroid-data/android
```

其它实例同理（`redroid12m__data.tar` → `android12m/` 等）。

## 5. 安装应用

见 [fnOS 应用与网关](03-app.md)。控制台首次启动会自动生成 5 个实例配置，指向 `/path/to/redroid-data/android*`。

## 6. 验证

- 控制台能看到 5 个实例
- 启动 Android 13，`adb connect NAS:5556` 成功
- 点「画面」能出图
- 数据目录里有旧的用户数据
