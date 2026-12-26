# JDCloud RE-CP-02（鲁班路由器）OpenWrt 定制固件

基于 **官方 OpenWrt 25.12.5**（ramips/mt7621）为 **京东云 RE-CP-02（鲁班）** 打造的定制固件。
设计原则：**基础功能全部烧入固件镜像（出厂即有、无需联网）；iStore 相关扩展仅在联网后自动下载到 TF 卡**。

---

## 一、固件内置功能（烧入 flash / squashfs，开箱即用）

| 功能 | 说明 |
|---|---|
| 指示灯状态机 | `/usr/sbin/ledstate.sh`，红/蓝/绿三色诊断；按**默认路由**判断上行（有线 wan 与 wwan WiFi STA 都适用） |
| WiFi 热点 | `TianYiWiFi`，2.4G + 5G 双频，**开放无密码** |
| 无线 Mesh 组网 | `TianYiMesh`（802.11s / SAE），同固件设备自动互连；支持有线回程 |
| 上游 WiFi（STA）| **不预置**：自行在「网络 → 无线」扫描并加入你的 WiFi（见下文） |
| 自动挂载硬盘 | 开机自动把 TF/eMMC 的 ext4 分区挂为 `/overlay`（extroot），**不依赖网络** |
| 防火墙 | wan zone 已预留 `wwan` 网络名，配好 STA 后可直接 NAT 上网 |

> 以上全部在固件镜像里，**首次启动即生效**，断网也能用。

### 配置上游 WiFi（联网上网口）

固件**不预置**任何上游 WiFi 的 SSID/密码。刷完后请自行配置：

- **Web**：网络 → 无线 → 在 2.4G（radio0）点「扫描」→ 选你的 WiFi 输入密码 →
  「网络」选 `wan`（或新建网络如 `wwan`，并确认它在 wan 防火墙区）→ 保存并应用。
- **命令行**：

```sh
uci set wireless.wwan=wifi-iface
uci set wireless.wwan.device='radio0'
uci set wireless.wwan.network='wwan'
uci set wireless.wwan.mode='sta'
uci set wireless.wwan.ssid='你的WiFi'
uci set wireless.wwan.encryption='psk2'
uci set wireless.wwan.key='你的密码'
uci commit wireless
uci set network.wwan=interface
uci set network.wwan.proto='dhcp'
uci commit network
wifi reload
```

`wwan` 已在防火墙 wan 区里，配好后可直接上网。有线 WAN 则把网线插到 wan 口即可（`wan` 接口默认 DHCP）。

### 重置（Reset 键按住约 10 秒）之后

`factoryreset` 会清掉 extroot 上的配置和已装包（回到出厂模板状态）：TianYiWiFi AP、mesh 还在，但**上游 WiFi（wwan）不会自动有**（已不预置）→ 需要重新在「网络 → 无线」扫描加入你的 WiFi（或上面的 uci 命令）。配好并能上网之后，autoprov 会自动重装 iStore / extras / docker 等全部内容，无需手动（v3.27 固件已含 is-opkg 的 mipsel feed 补丁等）。

## 二、联网后自动下载到 TF 卡（/overlay）的内容

固件检测到网络正常后，由 `/usr/sbin/autoprov.sh` 自动下载并安装到 TF 卡 overlay：

- **iStore 应用商店**（luci-app-store）
- **argon 主题**
- **quickstart / istorex**（首页向导、网络向导）
- 服务/存储：samba4、ttyd、ddns、upnp、wol、hd-idle、diskman、cifs（**nfs 已移除**：上游 kernel bug #25747，加载 sunrpc 会崩）
- **oaf / appfilter**（应用过滤）
- unishare（文件共享，自带 Samba + WebDAV）、luci-fan
- **docker 全家桶**：dockerd / containerd / runc / tini / docker CLI + dockergo 管理界面

这些**不烧入固件**，只在联网后下载，保持固件精简、TF 卡可拔插重置。

## 三、下载内容说明

| 文件 | 用途 |
|---|---|
| `openwrt-25.12.5-ramips-mt7621-jdcloud_re-cp-02-squashfs-sysupgrade.bin` | 固件本体（OpenWrt 用户用 sysupgrade 刷入） |
| `istore-extras.tar.gz` | iStore 扩展整合包（固件联网后自动下载） |
| `istore-extras.tar.gz.001` / `.002` | 同上的分片（Gitee 单文件 100MB 限制，下载后 `cat` 合并） |

- **GitHub**：`istore-extras.tar.gz` 为单一完整文件。
- **Gitee**：因单附件 100MB 上限，拆为 `.001` + `.002` 两片；固件脚本会自动下载并合并校验。
- **bootloader（u-boot）**：RE-CP-02 的 u-boot 为出厂既有，**正常升级无需改动**；本包提供的是 OpenWrt 系统镜像。

### 校验值（SHA256）

```
固件 sysupgrade.bin : fe95ecd28baf8f848ddd4b9c1659c83b6a48bb1745f96b96db31c61a28af94b6
istore-extras.tar.gz: 741651f838567d2d039af3fda6eaa6e93b85c407ed9bacf0097ec100b8b5ce1f
```

> **国内网络优化**：固件内 `autoprov` 会自动把官方 apk 源 `downloads.openwrt.org` 切换到清华 TUNA 镜像
> （仅换域名、保留原路径），否则国内拉官方源极慢。海外用户如需改回，编辑
> `/etc/apk/repositories.d/distfeeds.list` 或去掉 `autoprov.sh` 里的 `use_fast_apk_mirror` 即可。

## 四、刷机方法

### A. 当前已是 OpenWrt / iStoreOS（推荐）

```sh
# 把固件传到路由器 /tmp 后：
sha256sum /tmp/openwrt-*.bin        # 核对校验值
sysupgrade -n /tmp/openwrt-*.bin    # -n 不保留配置，全新首启
```

或 Web 界面：系统 → 备份/升级 → 刷写固件（不保留配置）。

### B. 原厂固件 → OpenWrt

RE-CP-02 原厂转 OpenWrt 通常需借助 u-boot/tftp 恢复模式或串口，具体视原厂版本而定。刷入 OpenWrt 后，后续升级用上面的 sysupgrade 即可。

### 首启行为

1. 首次启动自动应用内置网络/无线/防火墙配置；
2. 检测到 TF/eMMC 硬盘后自动挂载为 `/overlay` 并重启一次；
3. 联网后自动下载 iStore 扩展包到 TF 卡并安装。

## 版本更新（近期）

- **v3.27**：修复 iStore 商店「安装」按钮 —— iStore 官方 repo 没有 mipsel_24kc 架构 feed（`repo-apk/mipsel_24kc/isfeeds.conf` 404）导致 `is-opkg update` 失败；用 OpenWrt 官方 TUNA mipsel 源生成本地 arch feed，并给 is-opkg 打「拉不到就回退本地」的补丁。另给 dockerd 配 registry mirrors（docker.1ms.run / docker.m.daocloud.io）。iStore 149 个应用实测 88 个可装，61 个因依赖的二进制只有 arm/x86 版本而装不了。
- **v3.26**：补装 `kmod-veth`（Docker bridge 网络必需；之前 `docker run` 报 veth pair `operation not supported`，装后 bridge 正常）；崩溃回滚后自动清理 0 字节的 modules.d 残留并重载 batman-adv（之前会中断 kmodloader 导致 bat0/mesh 不加载）。
- **v3.25**：**修复 provisioning 阶段偶发整机卡死**。根因是 OpenWrt 上游 bug [openwrt/openwrt#25747](https://github.com/openwrt/openwrt/issues/25747)（ramips/mt7621 MIPS 模块加载器 PLT 超出 256MiB 跳转窗口）→ 加载 sunrpc.ko 时内核 paging fault → RCU stall。workaround：不再安装 NFS 服务端（nfs-kernel-server/nfs-utils），并把 nfs 的 modules.d 条目移到 `/etc/modules.d-off/`，不再自动加载 sunrpc。
- **v3.24**：针对首次 provision 重负载阶段偶发挂死/重启的加固：开机自动在 extroot 建 512M swap；检测不到无线接口时按依赖顺序 insmod 自动恢复 WiFi；syslog 落到 `/overlay/log/messages` 便于下次留证据。
- **v3.23**：移除固件里写死的上游 WiFi（`ziroom501` 及其密码）—— 无线模板不再预置 wwan STA iface，网络模板不再预置 wwan 接口；上游 WiFi 改由用户自行在「网络 → 无线」扫描加入（见上文「配置上游 WiFi」）。
- **v3.22**：修复 quickstart 首页一直转圈不显示数据 —— `istore_backend.lua` 还连旧的 TCP 3038，而 quickstart 0.18 的 HTTP API 在 unix socket `/var/run/quickstart/http.sock`（已改为连 socket）；补装 `bash`（设备列表/磁盘状态需要）和 `ip-tiny`（端口列表需要 `ip -json`，并修正 `/sbin/ip` 链接）。

- **v3.21**：修复扩展包解包后文件权限（tar 内文件为 0666，二进制 / init 脚本缺执行位）导致 **quickstart 首页跳转到「状态」**、ddnsto / webdav2 / unishare / nfs / cifs / mergerfs / luci-fan 等无法启用的问题；不再启用独立的 webdav2（与 unishare 自带的 WebDAV 端口冲突）；**指示灯改为按默认路由判断**，wwan 上网时显示绿灯。
- **v3.19**：dockerd 的 init 脚本补执行位，docker 自动启动。
- **v3.18**：扩展包优先 GitHub，30 秒内未下完自动回退 Gitee 分片。

## 五、自行编译

本项目用官方 **ImageBuilder + `FILES=v3/files` 叠加** 构建（不改 OpenWrt 源码）：

```sh
make image PROFILE=jdcloud_re-cp-02 PACKAGES="..." FILES="$PWD/v3/files"
```

GitHub Actions 工作流 `.github/workflows/build-openwrt-v3.yml` 一键构建。

## 六、目录结构

```
v3/
├── files/              # 叠加进固件根文件系统的自定义文件
│   ├── etc/jdcloud-v3/     # network / wireless 配置模板
│   ├── etc/uci-defaults/   # 首启脚本
│   ├── etc/rc.local        # 开机自启
│   └── usr/sbin/           # ledstate/meshrole/netdiag/autoprov 脚本
└── extras/             # iStore 扩展源 tar 包（已整合为单一发布包）
```

---

*固件本体 = 官方 OpenWrt 25.12.5；本项目内容均为叠加文件与脚本，不修改 OpenWrt 源码。*