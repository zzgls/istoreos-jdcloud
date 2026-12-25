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
| wwan STA 上网口 | 连接上游 WiFi（默认 `ziroom501`）获取外网 |
| 自动挂载硬盘 | 开机自动把 TF/eMMC 的 ext4 分区挂为 `/overlay`（extroot），**不依赖网络** |
| 防火墙 | wan zone 已包含 wwan，STA 上网可正常 NAT |

> 以上全部在固件镜像里，**首次启动即生效**，断网也能用。

## 二、联网后自动下载到 TF 卡（/overlay）的内容

固件检测到网络正常后，由 `/usr/sbin/autoprov.sh` 自动下载并安装到 TF 卡 overlay：

- **iStore 应用商店**（luci-app-store）
- **argon 主题**
- **quickstart / istorex**（首页向导、网络向导）
- 服务/存储：samba4、ttyd、ddns、upnp、wol、hd-idle、nfs、diskman、cifs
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
固件 sysupgrade.bin : 19e888472ad8a4ad09940fc5a0e3dad8334a479ffa413d06d0aa647dcf5b449a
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