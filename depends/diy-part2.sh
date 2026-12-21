#!/bin/bash
#================================================================
# DIY Part 2 - 在 make defconfig 之前执行
# 目标设备: JDCloud RE-CP-02 (京东云无线宝 鲁班)
#
# 上游 istoreos-24.10 已自带（无需写入）:
#   - target/linux/ramips/dts/mt7621_jdcloud_re-cp-02.dts
#     (gmac1=wan 独立PHY, switch lan1-3; Factory 分区 nvmem 自动读 MAC/校准)
#   - mt7621.mk 的 Device/jdcloud_re-cp-02
#     (IMAGE_SIZE 16000k; DEVICE_PACKAGES: kmod-mt7915-firmware kmod-mmc-mtk)
#
# 本脚本补充:
#   1. 02_network 网口定义 (标准 WAN+LAN: lan1 lan2 lan3 + wan)
#   2. 默认 LAN IP -> 192.168.100.1
#   3. .config 设备行与主题
#================================================================
set -e

echo "===== DIY Part 2 开始 (JDCloud RE-CP-02) ====="

# ===== 确认 Argon 主题已被 feeds 加载 =====
echo "检查 Argon 主题..."
if [ -d "feeds/kenzok8/luci-theme-argon" ] || [ -d "feeds/argon_theme" ]; then
    echo "Argon 主题 feed 已加载"
else
    echo "警告: Argon 主题 feed 未找到，尝试直接克隆..."
    if [ ! -d "package/luci/themes/luci-theme-argon" ]; then
        git clone --depth 1 https://github.com/jerrykuku/luci-theme-argon.git \
            package/luci/themes/luci-theme-argon 2>/dev/null || true
    fi
    if [ ! -d "package/luci/applications/luci-app-argon-config" ]; then
        git clone --depth 1 https://github.com/jerrykuku/luci-app-argon-config.git \
            package/luci/applications/luci-app-argon-config 2>/dev/null || true
    fi
fi

# ===== 核对上游设备支持 =====
echo "核对 RE-CP-02 设备支持 (应已在上游)..."
DTS_FILE="target/linux/ramips/dts/mt7621_jdcloud_re-cp-02.dts"
if [ -f "$DTS_FILE" ]; then
    echo "[OK] DTS 已存在: $DTS_FILE"
else
    echo "[WARN] 未找到 DTS: $DTS_FILE"
fi
MK_FILE="target/linux/ramips/image/mt7621.mk"
if grep -q "jdcloud_re-cp-02" "$MK_FILE" 2>/dev/null; then
    echo "[OK] mt7621.mk 已包含 jdcloud_re-cp-02 设备定义"
else
    echo "[WARN] mt7621.mk 缺少 jdcloud_re-cp-02 设备定义"
fi

# ===== eMMC 版鲁班启动修复: DEVICE_PACKAGES 换用上游 SD 驱动 =====
# istoreos-24.10 的 mt7621.mk 给 re-cp-02 配的是 kmod-mmc-mtk (下游驱动),
# eMMC 版鲁班刷入后无法启动 (恩山 tid-8449025 实测; openwrt commit 0764e30
# 说明 kmod-sdhci-mt7620 与 kmod-mmc-mtk 冲突, 前者为上游实现)。
# 把设备定义里的 kmod-mmc-mtk 替换为 kmod-sdhci-mt7620。
if [ -f "$MK_FILE" ]; then
    echo "修补 mt7621.mk: kmod-mmc-mtk -> kmod-sdhci-mt7620 (eMMC 版启动修复)..."
    sed -i '/define Device\/jdcloud_re-cp-02/,/endef/ s/kmod-mmc-mtk/kmod-sdhci-mt7620/' "$MK_FILE"
    grep -A6 "define Device/jdcloud_re-cp-02" "$MK_FILE" | grep "DEVICE_PACKAGES" || true
fi

# ===== uci-defaults 首启默认配置 (主题/时区/主机名 + 网络, 幂等) =====
# 注意: diy-part2 在 diy-part1 之后执行, 会覆盖 diy-part1 写的同名文件,
#       所以主题/时区/主机名/网络 全部在这里统一设置, 避免丢失。
echo "写入 uci-defaults 99-jdcloud-defaults..."
mkdir -p package/base-files/files/etc/uci-defaults
cat > package/base-files/files/etc/uci-defaults/99-jdcloud-defaults << 'EOF'
#!/bin/sh
# JDCloud RE-CP-02 (京东云鲁班) 首启默认配置 — 幂等, 可安全重复执行
# 统一设置: Argon 主题 / 时区 / 主机名 / LAN 192.168.100.1 + DHCP

# ===== 默认主题 Argon =====
uci set luci.main.mediaurlbase='/luci-static/bootstrap' 2>/dev/null || true
uci commit luci 2>/dev/null || true

# ===== 时区 / 主机名 =====
uci set system.@system[0].timezone='CST-8'
uci set system.@system[0].zonename='Asia/Shanghai'
uci set system.@system[0].hostname='iStoreOS'
uci commit system

# ===== 网络 (LAN 192.168.100.1 + DHCP, 不覆盖已有合法配置) =====
uci -q get network.lan >/dev/null 2>&1 || {
    uci set network.lan=interface
    uci set network.lan.proto='static'
}
uci set network.lan.ipaddr='192.168.100.1'
uci set network.lan.netmask='255.255.255.0'
uci -q get dhcp.lan >/dev/null 2>&1 || {
    uci set dhcp.lan=dhcp
    uci set dhcp.lan.interface='lan'
    uci set dhcp.lan.start='100'
    uci set dhcp.lan.limit='150'
    uci set dhcp.lan.leasetime='12h'
}
uci commit network
uci commit dhcp
exit 0
EOF
chmod +x package/base-files/files/etc/uci-defaults/99-jdcloud-defaults

# ===== 注入 02_network: 标准 WAN+LAN =====
# RE-CP-02 口位: lan1/lan2/lan3 = 交换机口1-3, wan = gmac1 独立 PHY (ethphy4)
# 注意: dtsi 中 port@4 默认 disabled, 不存在 lan4, 必须显式指定 (不能走默认分支)
# MAC 无需处理: DTS 已通过 nvmem 从 Factory 分区读取 (gmac0/gmac1 各一个)
BOARD_NETWORK_FILE="target/linux/ramips/mt7621/base-files/etc/board.d/02_network"
if [ -f "$BOARD_NETWORK_FILE" ]; then
    echo "注入 RE-CP-02 到 02_network..."
    python3 - << 'PY'
from pathlib import Path
p = Path("target/linux/ramips/mt7621/base-files/etc/board.d/02_network")
text = p.read_text()
if "jdcloud,re-cp-02" not in text:
    iface = """\tjdcloud,re-cp-02)
\t\tucidef_set_interfaces_lan_wan "lan1 lan2 lan3" "wan"
\t\t;;
"""
    marker = "ramips_setup_interfaces()"
    idx = text.find(marker)
    if idx >= 0:
        case_idx = text.find("case $board in", idx)
        if case_idx >= 0:
            insert_at = text.find("\n", case_idx) + 1
            text = text[:insert_at] + iface + text[insert_at:]
            p.write_text(text)
            print("02_network 注入完成")
for line in p.read_text().splitlines():
    if "re-cp-02" in line or '"lan1 lan2 lan3"' in line:
        print("  " + line.strip())
PY
fi

# ===== 确保关键配置项写入 .config =====
echo "确保关键配置项..."
if [ -f .config ]; then
    if ! grep -q "CONFIG_TARGET_ramips_mt7621_DEVICE_jdcloud_re-cp-02=y" .config; then
        echo "CONFIG_TARGET_ramips_mt7621_DEVICE_jdcloud_re-cp-02=y" >> .config
    fi
    sed -i '/CONFIG_PACKAGE_luci-theme-istoreui/d' .config 2>/dev/null || true
    sed -i '/CONFIG_PACKAGE_luci-theme-istoreui-dark/d' .config 2>/dev/null || true
fi

# ===== 默认 LAN IP -> 192.168.100.1 (iStoreOS 惯例, 避免与光猫 192.168.1.x 冲突) =====
echo "设置默认 LAN IP 为 192.168.100.1..."
if [ -f package/base-files/files/bin/config_generate ]; then
    sed -i 's/192\.168\.1\.1/192.168.100.1/g' package/base-files/files/bin/config_generate
fi
if [ -d package/istoreos-files ]; then
    grep -rl '192\.168\.1\.1' package/istoreos-files 2>/dev/null | while read -r f; do
        sed -i 's/192\.168\.1\.1/192.168.100.1/g' "$f"
    done
fi

# v2.4 修复: band 必须小写 '2g'/'5g'。netifd-wireless.sh 的 case 分支大小写敏感,
# 写 '5G' + channel 'auto' 会被误归一成 2g/hwmode=g, 导致 5G radio 起不来。

# ===== v2.3: 直接烤入完整网络/系统/WiFi 配置 (不依赖首次启动生成) =====
# 原因: v2.2 开机后 LAN 全静默。squashfs 里本就没有 /etc/config/network,
# 完全依赖首次启动 config_generate + uci commit 写入 overlay。若该步骤失败,
# netifd 就没有任何接口配置。这里把完整配置直接放进 base-files (rootfs 只读层),
# 不依赖 uci-defaults / config_generate / overlay 是否工作。
echo "烤入 /etc/config/network + system + wireless ..."
mkdir -p package/base-files/files/etc/config

cat > package/base-files/files/etc/config/network << 'NETCFG'
config interface 'loopback'
	option device 'lo'
	option proto 'static'
	option ipaddr '127.0.0.1'
	option netmask '255.0.0.0'

config globals 'globals'
	option ula_prefix 'auto'
	option packet_steering '1'

config device
	option name 'br-lan'
	option type 'bridge'
	list ports 'lan1'
	list ports 'lan2'
	list ports 'bat0'

config interface 'lan'
	option device 'br-lan'
	option proto 'static'
	option ipaddr '192.168.100.1'
	option netmask '255.255.255.0'
	option ip6assign '60'

config interface 'wan'
	option device 'wan'
	option proto 'dhcp'

config interface 'wan6'
	option device 'wan'
	option proto 'dhcpv6'

# ===== v2.6: batman-adv 自适应组网 =====
config interface 'bat0'
	option proto 'batadv'
	option routing_algo 'BATMAN_IV'
	option gw_mode 'off'
	option bridge_loop_avoidance '1'
	option distributed_arp_table '1'
	option fragmentation '1'
	option multicast_mode '0'

# 无线 802.11s mesh 口 (wifi-iface mesh0 会绑定到这个网络接口)
config interface 'batmesh'
	option proto 'batadv_hardif'
	option master 'bat0'

# lan3 作为有线回程口: 两台同固件设备的 lan3 相连 -> batman 走有线 (优先于 5G mesh)
config interface 'batlan3'
	option proto 'batadv_hardif'
	option device 'lan3'
	option master 'bat0'
NETCFG

cat > package/base-files/files/etc/config/system << 'SYSCFG'
config system
	option hostname 'iStoreOS'
	option timezone 'CST-8'
	option zonename 'Asia/Shanghai'
	option ttylogin '0'
	option log_size '128'
	option urandom_seed '0'

config timeserver 'ntp'
	option enabled '1'
	option enable_server '0'
	list server '0.openwrt.pool.ntp.org'
	list server '1.openwrt.pool.ntp.org'
	list server '2.openwrt.pool.ntp.org'
	list server '3.openwrt.pool.ntp.org'
SYSCFG

cat > package/base-files/files/etc/config/wireless << 'WLCFG'
config wifi-device 'radio0'
	option type 'mac80211'
	option phy 'phy0'
	option band '2g'
	option channel 'auto'
	option htmode 'HE20'
	option country 'CN'
	option disabled '0'

config wifi-iface 'default_radio0'
	option device 'radio0'
	option network 'lan'
	option mode 'ap'
	option ssid 'TianYiWiFi'
	option encryption 'none'
	option ieee80211k '1'
	option ieee80211v '1'

config wifi-device 'radio1'
	option type 'mac80211'
	option phy 'phy1'
	option band '5g'
	# v2.5: 固定非 DFS 信道 36 (ACS 选 52/60/64 都是 DFS 会等 60s CAC 才广播)
	option channel '36'
	option htmode 'HE80'
	option country 'CN'
	option disabled '0'

config wifi-iface 'default_radio1'
	option device 'radio1'
	option network 'lan'
	option mode 'ap'
	option ssid 'TianYiWiFi'
	option encryption 'none'
	option ieee80211k '1'
	option ieee80211v '1'

# v2.6: 5G 802.11s 无线 Mesh 回程 (同固件=同 mesh_id/密码 -> 自动互连)
config wifi-iface 'mesh0'
	option device 'radio1'
	option network 'batmesh'
	option mode 'mesh'
	option mesh_id 'TianYiMesh'
	option encryption 'sae'
	option key 'TianYiMesh8888'
	option mesh_fwding '0'
WLCFG

chmod 644 package/base-files/files/etc/config/network package/base-files/files/etc/config/system package/base-files/files/etc/config/wireless

# ===== LED 状态机: 改 DTS 别名 + 红常亮默认态 =====
# 红常亮=电源/硬件OK (gpio-leds default-state=on, 内核点亮)
# 红闪=启动中 (led-boot=red -> diag.sh preinit 闪烁)
# 蓝常亮=系统OK (led-running=blue -> diag.sh done 常亮)
# 之后由 /usr/sbin/ledstate.sh 接管: 蓝闪/绿常亮/绿闪
if [ -f "$DTS_FILE" ]; then
python3 - << 'PY'
from pathlib import Path
p = Path("target/linux/ramips/dts/mt7621_jdcloud_re-cp-02.dts")
t = p.read_text()
t = t.replace("led-boot = &led_status_blue;", "led-boot = &led_status_red;")
t = t.replace("led-running = &led_status_green;", "led-running = &led_status_blue;")
old = ('led_status_red: led-0 {\n'
       '\t\t\tcolor = <LED_COLOR_ID_RED>;\n'
       '\t\t\tfunction = LED_FUNCTION_STATUS;\n'
       '\t\t\tgpios = <&gpio 6 GPIO_ACTIVE_LOW>;\n')
if 'default-state = "on";' not in t and old in t:
    t = t.replace(old, old + '\t\t\tdefault-state = "on";\n')
p.write_text(t)
for line in t.splitlines():
    if 'led-' in line or 'default-state' in line:
        print("  " + line.strip())
PY
fi

echo "写入 LED 守护脚本 ledstate.sh + rc.local ..."
mkdir -p package/base-files/files/usr/sbin
cat > package/base-files/files/usr/sbin/ledstate.sh << 'LEDSCRIPT'
#!/bin/sh
# v2.7: JDCloud RE-CP-02 (鲁班) 三色状态 LED 诊断状态机
# 红常亮   : 电源/硬件 OK                 (DTS gpio-leds default-state=on)
# 红闪     : 启动中                       (DTS led-boot=red, diag.sh preinit)
# 蓝常亮   : 系统 OK, 但 WAN 口没插网线   (wan carrier = 0)
# 蓝慢闪   : 有链路, 但没拿到 IP / 没拨上号 (1s 亮 / 1s 灭, PPPoE 失败 / DHCP 无响应)
# 蓝快闪   : 拿到 IP 但 ping 不通网关      (0.25s 亮 / 0.25s 灭 -> 光猫/上级路由问题)
# 蓝+绿快闪: 网关通但外网/DNS 不通         (蓝绿 0.25s 交替 -> 可能欠费/上游故障)
# 绿常亮   : 外网正常
# 绿闪     : 网络波动 (偶发失败; 连续 3 次才切到对应的故障灯)

LEDS=/sys/class/leds
PIDFILE=/var/run/ledstate.pid
TARGET=223.5.5.5

find_led() {
	for p in "$LEDS"/*"$1"*; do
		[ -d "$p" ] && { echo "$p"; return 0; }
	done
	return 1
}

RED=$(find_led red)
BLUE=$(find_led blue)
GREEN=$(find_led green)

for l in "$RED" "$BLUE" "$GREEN"; do
	[ -n "$l" ] && echo none > "$l/trigger" 2>/dev/null
done

led() { [ -n "$1" ] && echo "$2" > "$1/brightness" 2>/dev/null; }

# 0.25s 粒度软件闪灯 (busybox sleep 不支持小数; ucode 的 sleep(ms) 可以)
sleeptick() { ucode -e 'sleep(250);' >/dev/null 2>&1; }

# state: ok | flap | nolink | noip | nogw | noinet
# n: 0..11 (12 x 0.25s = 3s)
paint() {
	st="$1"; n="$2"
	case "$st" in
	flap)
		if [ $((n % 4)) -lt 2 ]; then led "$GREEN" 1; else led "$GREEN" 0; fi
		led "$BLUE" 0
		;;
	noip)
		if [ $((n % 8)) -lt 4 ]; then led "$BLUE" 1; else led "$BLUE" 0; fi
		led "$GREEN" 0
		;;
	nogw)
		if [ $((n % 2)) -eq 0 ]; then led "$BLUE" 1; else led "$BLUE" 0; fi
		led "$GREEN" 0
		;;
	noinet)
		if [ $((n % 2)) -eq 0 ]; then led "$BLUE" 1; led "$GREEN" 0; else led "$BLUE" 0; led "$GREEN" 1; fi
		;;
	*)
		led "$BLUE" 1; led "$GREEN" 0
		;;
	esac
}

# 从近到远逐级分类: 网线 -> IP/拨号 -> 网关 -> 外网 -> DNS
classify() {
	if [ "$(cat /sys/class/net/wan/carrier 2>/dev/null)" != "1" ]; then
		echo nolink; return
	fi

	st=$(ubus call network.interface.wan status 2>/dev/null)
	if ! echo "$st" | grep -q '"ipv4-address"'; then
		echo noip; return
	fi

	gw=$(ip route 2>/dev/null | awk '$1 == "default" { print $3; exit }')
	[ -n "$gw" ] || { echo noip; return; }

	ping -c 1 -W 2 -q "$gw" >/dev/null 2>&1 || { echo nogw; return; }
	ping -c 1 -W 2 -q "$TARGET" >/dev/null 2>&1 || { echo noinet; return; }
	nslookup www.baidu.com 127.0.0.1 >/dev/null 2>&1 || { echo noinet; return; }

	echo ok
}

run() {
	# 刚进用户态: 先蓝常亮 (系统 OK), 再按网络状态切
	led "$BLUE" 1; led "$GREEN" 0; led "$RED" 0
	sleep 2

	state=init
	fails=0
	lastsig=""
	while :; do
		c=$(classify)

		case "$state" in
		init)
			if [ "$c" = ok ]; then state=ok; else state="$c"; fi
			fails=0
			;;
		ok)
			if [ "$c" = ok ]; then fails=0; else fails=1; state=flap; fi
			;;
		flap)
			if [ "$c" = ok ]; then state=ok; fails=0
			else
				fails=$((fails + 1))
				[ "$fails" -ge 3 ] && state="$c"
			fi
			;;
		*)
			state="$c"
			;;
		esac

		sig="$state/$c/$fails"
		if [ "$sig" != "$lastsig" ]; then
			logger -t ledstate "state=$state cause=$c fails=$fails" 2>/dev/null
			lastsig="$sig"
		fi

		case "$state" in
		ok)
			led "$GREEN" 1; led "$BLUE" 0
			sleep 3
			;;
		nolink)
			led "$BLUE" 1; led "$GREEN" 0
			sleep 3
			;;
		*)
			n=0
			while [ "$n" -lt 12 ]; do
				paint "$state" "$n"
				n=$((n + 1))
				sleeptick
			done
			;;
		esac
	done
}

start() {
	[ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null && return 0
	run >/dev/null 2>&1 &
	echo $! > "$PIDFILE"
}

stop() {
	[ -f "$PIDFILE" ] && kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null
	rm -f "$PIDFILE"
}

case "$1" in
	start) start ;;
	stop) stop ;;
	classify) classify ;;
	*) run ;;
esac
LEDSCRIPT
chmod +x package/base-files/files/usr/sbin/ledstate.sh

cat > package/base-files/files/etc/rc.local << 'RCLOCAL'
#!/bin/sh
# JDCloud RE-CP-02: 启动 LED 状态守护 (网络 OK -> 绿常亮, 波动 -> 绿闪, 不通 -> 蓝闪)
[ -x /usr/sbin/ledstate.sh ] && /usr/sbin/ledstate.sh start >/dev/null 2>&1
[ -x /usr/sbin/meshrole.sh ] && /usr/sbin/meshrole.sh start >/dev/null 2>&1
exit 0
RCLOCAL
chmod +x package/base-files/files/etc/rc.local

# ===== v2.4: 修复 overlay 挂载 —— /usr/sbin/mount_root 遮蔽了标准 /sbin/mount_root =====
# iStoreOS 24.10 的 /etc/preinit: PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
# /usr/sbin/mount_root 是 iStoreOS 的 ext4-overlay 版脚本: 从"启动盘第3分区"找 ext4 overlay,
# 在 MTD/ramips 上 get_overlay_partition 失败后直接结束, 从不回落到标准 fstools /sbin/mount_root。
# 结果: rootfs 一直只读 (overlay 没挂) -> v2.2 network 静默; v2.3 dropbear 无 hostkey 退出, SSH 22 不通。
# 修法: 在 PATH 最前面的 /usr/local/sbin 放包装脚本, 转给标准 /sbin/mount_root (squashfs+jffs2 流程)。
echo "写入 /usr/local/sbin/mount_root 包装 (使用标准 fstools mount_root)..."
mkdir -p package/base-files/files/usr/local/sbin
cat > package/base-files/files/usr/local/sbin/mount_root << 'MRWRAP'
#!/bin/sh
# iStoreOS 的 /usr/sbin/mount_root 只支持 ext4 数据分区, 在 MTD/ramips 上会失败。
# 这里转给 fstools 提供的标准 /sbin/mount_root (squashfs + jffs2 rootfs_data)。
exec /sbin/mount_root "$@"
MRWRAP
chmod +x package/base-files/files/usr/local/sbin/mount_root

# ===== v2.5: /sbin/firstboot 的 MTD 支持 (reset 才能用) =====
# iStoreOS 的 /sbin/firstboot (jffs2reset -> 同文件) 只认 ext4 数据分区 (第3分区), 在 MTD/ramips 上
# 走 get_overlay_partition 直接失败 exit 1 -> LuCI 的"恢复出厂设置" (fs.exec('/sbin/firstboot',['-r','-y'])) 无效。
# 换成 MTD 版: 擦除 rootfs_data 分区 (回到 0xFF) -> 下次启动标准 fstools mount_root 重新格式化 jffs2。
# 注意擦除后必须 reboot -f (走 procd 的普通 reboot 会卡住, 实测)。烤进 squashfs 的配置不受影响。
cat > package/base-files/files/sbin/firstboot << 'FIRSTBOOT'
#!/bin/sh
# v2.5: MTD/ramips compatible firstboot for JDCloud RE-CP-02
# iStoreOS 的 firstboot 只支持 ext4 overlay 数据分区, MTD 上 get_overlay_partition 失败。
# 这里改成擦除 rootfs_data MTD 分区 (回到 0xFF), 下次启动标准 fstools mount_root
# 会重新建 jffs2 overlay; squashfs rootfs 里烤入的配置不受影响。

CONFIRM=n
REBOOT=n
while [ $# -gt 0 ]; do
	case "$1" in
		-y) CONFIRM=y ;;
		-r) REBOOT=y ;;
	esac
	shift
done

if [ "$CONFIRM" != "y" ]; then
	echo "This will erase all settings and remove any installed packages. Are you sure? [N/y]"
	read a
	[ "$a" = "y" ] || [ "$a" = "Y" ] || exit 1
fi

name=$(cat /proc/mtd 2>/dev/null | sed -n 's/^\(mtd[0-9]*\):.*"rootfs_data".*/\1/p' | head -1)
[ -n "$name" ] || { echo "rootfs_data MTD partition not found" >&2; exit 1; }

/sbin/mtd erase rootfs_data || { echo "mtd erase failed" >&2; exit 1; }
sync
[ "$REBOOT" = "y" ] && reboot -f
exit 0
FIRSTBOOT
chmod +x package/base-files/files/sbin/firstboot
echo "firstboot: MTD 版已写入"
# ===== 显示最终配置摘要 =====
echo "===== 配置摘要 ====="
echo "目标平台: ramips/mt7621"
echo "目标设备: jdcloud_re-cp-02 (JDCloud RE-CP-02 鲁班)"
echo "源码分支: $ISTOREOS_BRANCH"
echo "主题: Argon"
echo "网络: 标准 WAN+LAN (wan=DHCP, lan1-3=桥接)"
echo "路由器 IP: 192.168.100.1"
echo "管理员密码: 无预设 (首次登录自行设置)"
echo "固件目标: < 15.5MB (16MB flash)"

echo "===== DIY Part 2 完成 ====="

# ===== v2.6: 自适应组网 (batman-adv) 脚本 + 上网向导 LuCI 页面 =====
echo "写入 v2.6 meshrole.sh / 上网向导 / WiFi 快速设置 ..."
mkdir -p package/base-files/files/usr/lib/lua/luci/controller package/base-files/files/usr/lib/lua/luci/model/cbi

cat > package/base-files/files/usr/sbin/meshrole.sh << 'MESHROLE_EOF'
#!/bin/sh
# v2.6: adaptive mesh role daemon for JDCloud RE-CP-02
#  WAN has internet            -> gateway: 192.168.100.1, DHCP server on, batman gw_mode server
#  another batman gateway seen -> node:    192.168.100.<MAC-derived>, DHCP off, gw_mode client
#  else (standalone)           -> gateway-like (192.168.100.1, DHCP on, gw_mode server)
# Run from /etc/rc.local. Re-check every 20s; reset ip/dhcp only when the role changes.

STATE=/tmp/meshrole.state
PIDFILE=/var/run/meshrole.pid

log() { logger -t meshrole "$*"; }

wan_online() {
	st=$(ubus call network.interface.wan status 2>/dev/null)
	echo "$st" | grep -q '"ipv4-address"' || return 1
	dev=$(echo "$st" | sed -n 's/.*"l3_device": *"\([^"]*\)".*/\1/p' | head -1)
	[ -n "$dev" ] || dev=wan
	ping -c 1 -W 2 -I "$dev" 223.5.5.5 >/dev/null 2>&1
}

other_gateway() {
	out=$(batctl meshif bat0 gwl 2>/dev/null) || return 1
	[ -z "$out" ] && return 1
	self=$(cat /sys/class/net/bat0/address 2>/dev/null)
	echo "$out" | grep -E '^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}' | grep -vi "$self" | grep -q .
}

node_ip() {
	mac=$(cat /sys/class/net/eth0/address 2>/dev/null)
	last=${mac##*:}
	n=$((0x$last % 70 + 20))
	echo "192.168.100.$n"
}

set_gw_mode() {
	batctl meshif bat0 gw_mode "$1" >/dev/null 2>&1
}

apply_role() {
	role="$1"
	if [ "$role" = gateway ]; then
		set_gw_mode server
		uci -q set dhcp.lan.ignore=0
		uci -q commit dhcp
		/etc/init.d/dnsmasq restart >/dev/null 2>&1
		cur=$(uci -q get network.lan.ipaddr)
		if [ "$cur" != "192.168.100.1" ]; then
			uci -q set network.lan.ipaddr='192.168.100.1'
			uci -q commit network
			/etc/init.d/network reload >/dev/null 2>&1
		fi
		log "role=gateway ip=192.168.100.1 gw_mode=server"
	else
		set_gw_mode client
		uci -q set dhcp.lan.ignore=1
		uci -q commit dhcp
		/etc/init.d/dnsmasq restart >/dev/null 2>&1
		ip=$(node_ip)
		cur=$(uci -q get network.lan.ipaddr)
		if [ "$cur" != "$ip" ]; then
			uci -q set network.lan.ipaddr="$ip"
			uci -q commit network
			/etc/init.d/network reload >/dev/null 2>&1
		fi
		log "role=node ip=$ip gw_mode=client"
	fi
}

loop() {
	while :; do
		if wan_online; then
			role=gateway
		elif other_gateway; then
			role=node
		else
			role=gateway
		fi
		prev=$(cat "$STATE" 2>/dev/null)
		if [ "$role" != "$prev" ]; then
			echo "$role" > "$STATE"
			apply_role "$role"
		else
			if [ "$role" = gateway ]; then set_gw_mode server; else set_gw_mode client; fi
		fi
		sleep 20
	done
}

case "$1" in
	start)
		[ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null && exit 0
		loop >/dev/null 2>&1 &
		echo $! > "$PIDFILE"
		;;
	stop)
		[ -f "$PIDFILE" ] && kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null
		rm -f "$PIDFILE"
		;;
	*)
		exit 0
		;;
esac
MESHROLE_EOF
chmod 755 package/base-files/files/usr/sbin/meshrole.sh

cat > package/base-files/files/usr/lib/lua/luci/controller/netwizard.lua << 'NETWIZ_CTL_EOF'
local fs = require "nixio.fs"
module("luci.controller.netwizard", package.seeall)

function index()
	if not fs.access("/etc/config/network") then
		return
	end

	entry({"admin", "network", "wizard"}, alias("admin", "network", "wizard", "main"), _("上网向导"), 30).dependent = false
	entry({"admin", "network", "wizard", "main"}, cbi("netwizard"), _("上网向导"), 1)
end
NETWIZ_CTL_EOF

cat > package/base-files/files/usr/lib/lua/luci/model/cbi/netwizard.lua << 'NETWIZ_CBI_EOF'
local m, s, o

m = Map("network", translate("上网向导"),
	translate("选择 WAN 上网方式并填写参数，然后点“保存并应用”。WiFi 名称和密码在“WiFi 快速设置”里改。"))

s = m:section(NamedSection, "wan", "interface", translate("WAN 上网方式"))
s.addremove = false

o = s:option(ListValue, "proto", translate("上网方式"))
o:value("dhcp", translate("自动获取 (DHCP) — 光猫/上级路由直接插 WAN 口"))
o:value("pppoe", translate("宽带拨号 (PPPoE) — 需要账号密码"))
o:value("static", translate("静态 IP — 手动填地址"))
o.default = "dhcp"
o.rmempty = false

o = s:option(Value, "username", translate("PPPoE 用户名"))
o:depends("proto", "pppoe")

o = s:option(Value, "password", translate("PPPoE 密码"))
o.password = true
o:depends("proto", "pppoe")

o = s:option(Value, "ipaddr", translate("IP 地址"))
o:depends("proto", "static")

o = s:option(Value, "netmask", translate("子网掩码"))
o:depends("proto", "static")

o = s:option(Value, "gateway", translate("网关"))
o:depends("proto", "static")

o = s:option(Value, "dns", translate("DNS 服务器"))
o:depends("proto", "static")
o.description = translate("多个用空格分隔，例如 223.5.5.5 119.29.29.29")

return m
NETWIZ_CBI_EOF

cat > package/base-files/files/usr/lib/lua/luci/controller/wifisetup.lua << 'WIFISET_CTL_EOF'
local fs = require "nixio.fs"
module("luci.controller.wifisetup", package.seeall)

function index()
	if not fs.access("/etc/config/wireless") then
		return
	end

	entry({"admin", "network", "wifisetup"}, alias("admin", "network", "wifisetup", "main"), _("WiFi 快速设置"), 31).dependent = false
	entry({"admin", "network", "wifisetup", "main"}, cbi("wifisetup"), _("WiFi 快速设置"), 1)
end
WIFISET_CTL_EOF

cat > package/base-files/files/usr/lib/lua/luci/model/cbi/wifisetup.lua << 'WIFISET_CBI_EOF'
local m = Map("wireless", translate("WiFi 快速设置"),
	translate("修改 2.4G / 5G 的 WiFi 名称和密码。两台同固件设备请保持相同设置（自动组网/漫游用同一 SSID）。"))

local function add_iface(sid, title)
	local s = m:section(NamedSection, sid, "wifi-iface", title)
	s.addremove = false

	local o = s:option(Value, "ssid", translate("WiFi 名称 (SSID)"))
	o.rmempty = false
	o.default = "TianYiWiFi"

	o = s:option(ListValue, "encryption", translate("加密方式"))
	o:value("none", translate("无密码 / 开放"))
	o:value("psk2", translate("WPA2-PSK"))
	o:value("sae", translate("WPA3-SAE"))
	o.default = "none"

	o = s:option(Value, "key", translate("WiFi 密码"))
	o.password = true
	o.rmempty = true
	o.description = translate("开放网络不用填；加密至少 8 位。")

	return s
end

add_iface("default_radio0", "2.4G WiFi")
add_iface("default_radio1", "5G WiFi")

-- 802.11r: 只有加密(psk2/sae)时才开, 开放网不设(hostapd 的 FT 不支持开放)
m.on_after_commit = function(self)
	local w = require("luci.model.uci").cursor()
	for _, sid in ipairs({"default_radio0", "default_radio1"}) do
		local enc = w:get("wireless", sid, "encryption")
		if enc == "psk2" or enc == "sae" or enc == "psk-mixed" then
			w:set("wireless", sid, "ieee80211r", "1")
			w:set("wireless", sid, "mobility_domain", "4a6a")
			w:set("wireless", sid, "ft_over_ds", "1")
			w:set("wireless", sid, "ft_psk_generate_local", "1")
		else
			w:delete("wireless", sid, "ieee80211r")
		end
	end
	w:commit("wireless")
end

return m
WIFISET_CBI_EOF

echo "v2.6 自适应组网 / 向导 文件写入完成"

# ===== v2.7: LuCI 网络诊断页 =====
mkdir -p package/base-files/files/usr/lib/lua/luci/view
cat > package/base-files/files/usr/sbin/netdiag.sh << 'NETDIAG_EOF'
#!/bin/sh
# v2.7: 网络诊断报告 (给 LuCI「网络诊断」页显示)

echo "== 生成时间 =="
date
echo
echo "== WAN 物理链路 =="
c=$(cat /sys/class/net/wan/carrier 2>/dev/null)
case "$c" in
	1) echo "WAN 网线: 已连接 (carrier=1)" ;;
	0) echo "WAN 网线: 没插 / 无链路 (carrier=0)" ;;
	*) echo "WAN carrier: 未知" ;;
esac
echo "WAN operstate: $(cat /sys/class/net/wan/operstate 2>/dev/null)"
echo
echo "== WAN 接口状态 (ubus) =="
st=$(ubus call network.interface.wan status 2>/dev/null)
echo "$st" | grep -E '"(up|pending|proto|device|l3_device)":' | head -12
if echo "$st" | grep -q '"ipv4-address"'; then
	echo "IPv4: 已获取"
else
	echo "IPv4: 未获取 (没拨上号 / 还没拿到地址)"
fi
echo
echo "== 网关 / 外网 / DNS =="
gw=$(ip route 2>/dev/null | awk '$1 == "default" { print $3; exit }')
if [ -z "$gw" ]; then
	echo "默认网关: 无"
else
	echo "默认网关: $gw"
	if ping -c 1 -W 2 -q "$gw" >/dev/null 2>&1; then echo "ping 网关: 通"; else echo "ping 网关: 不通 (光猫/上级路由问题)"; fi
	if ping -c 1 -W 2 -q 223.5.5.5 >/dev/null 2>&1; then echo "ping 223.5.5.5: 通"; else echo "ping 223.5.5.5: 不通 (可能欠费/上游故障)"; fi
	if nslookup www.baidu.com 127.0.0.1 >/dev/null 2>&1; then echo "DNS 解析: 正常"; else echo "DNS 解析: 失败"; fi
fi
echo
echo "== LED 判定 (ledstate classify) =="
/usr/sbin/ledstate.sh classify
echo
echo "== 自适应组网 =="
echo "meshrole 状态: $(cat /tmp/meshrole.state 2>/dev/null)"
echo "LAN IP: $(uci -q get network.lan.ipaddr)"
if command -v batctl >/dev/null 2>&1; then
	echo "-- batman gateways --"
	batctl meshif bat0 gwl 2>&1 | head -8
	echo "-- batman neighbors --"
	batctl meshif bat0 n 2>&1 | head -12
fi
NETDIAG_EOF
chmod 755 package/base-files/files/usr/sbin/netdiag.sh
cat > package/base-files/files/usr/lib/lua/luci/controller/netdiag.lua << 'NETDIAGCTL_EOF'
module("luci.controller.netdiag", package.seeall)

function index()
	entry({"admin", "status", "netdiag"}, template("netdiag"), "网络诊断", 90).dependent = false
end
NETDIAGCTL_EOF
cat > package/base-files/files/usr/lib/lua/luci/view/netdiag.htm << 'NETDIAGHTM_EOF'
<%+header%>
<h2 name="content">网络诊断</h2>
<p>按「网线 → 拨号/IP → 网关 → 外网/DNS」逐级检查，和 LED 灯语对应（蓝常亮=没插网线，蓝慢闪=没拿到IP/没拨上号，蓝快闪=网关不通，蓝+绿快闪=外网或DNS不通）。</p>
<pre><%=luci.sys.exec("/usr/sbin/netdiag.sh")%></pre>
<%+footer%>
NETDIAGHTM_EOF
mkdir -p package/base-files/files/etc/uci-defaults
cat > package/base-files/files/etc/uci-defaults/99_theme_override << 'THEMEOVR_EOF'
#!/bin/sh
# v2.7: iStoreOS 99_theme prefers argon -> force bootstrap (sorts after 99_theme)
uci -q set luci.main.mediaurlbase='/luci-static/bootstrap'
uci -q commit luci
exit 0
THEMEOVR_EOF
chmod 755 package/base-files/files/etc/uci-defaults/99_theme_override
