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
uci set luci.main.mediaurlbase='/luci-static/argon' 2>/dev/null || true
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
    if ! grep -q "CONFIG_PACKAGE_luci-theme-argon=y" .config; then
        echo "CONFIG_PACKAGE_luci-theme-argon=y" >> .config
    fi
    if ! grep -q "CONFIG_PACKAGE_luci-app-argon-config=y" .config; then
        echo "CONFIG_PACKAGE_luci-app-argon-config=y" >> .config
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
	list ports 'lan3'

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
# JDCloud RE-CP-02 (鲁班) 三色状态 LED 守护脚本
# 红常亮: 电源/硬件 OK      (DTS gpio-leds default-state=on)
# 红闪  : 启动中            (DTS led-boot=red, diag.sh preinit)
# 蓝常亮: 系统 OK 已进系统  (led-running=blue, diag.sh done)
# 蓝闪  : 系统 OK 但网络不通
# 绿常亮: 系统 + 网络都 OK
# 绿闪  : 网络波动 (刚断线的过渡态, 连续 3 次探测失败转蓝闪)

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

led_off()   { [ -n "$1" ] && { echo none > "$1/trigger" 2>/dev/null; echo 0 > "$1/brightness" 2>/dev/null; }; }
led_on()    { [ -n "$1" ] && { echo none > "$1/trigger" 2>/dev/null; echo 1 > "$1/brightness" 2>/dev/null; }; }
led_blink() { [ -n "$1" ] && { echo timer > "$1/trigger" 2>/dev/null; echo 400 > "$1/delay_on" 2>/dev/null; echo 400 > "$1/delay_off" 2>/dev/null; }; }
all_off()   { led_off "$RED"; led_off "$BLUE"; led_off "$GREEN"; }

state_blue_on()     { all_off; led_on "$BLUE"; }
state_blue_blink()  { all_off; led_blink "$BLUE"; }
state_green_on()    { all_off; led_on "$GREEN"; }
state_green_blink() { all_off; led_blink "$GREEN"; }

run() {
	# 系统已进入用户态: 先蓝常亮, 再根据网络状况切换
	state_blue_on
	sleep 2

	state=init
	fails=0
	while :; do
		if ping -c 1 -W 2 -q "$TARGET" >/dev/null 2>&1; then
			fails=0
			if [ "$state" != ok ]; then
				state=ok
				state_green_on
				logger -t ledstate "network ok -> green solid"
			fi
		else
			case "$state" in
				ok)
					state=flap; fails=1
					state_green_blink
					logger -t ledstate "network flap -> green blink"
					;;
				flap)
					fails=$((fails+1))
					if [ $fails -ge 3 ]; then
						state=down
						state_blue_blink
						logger -t ledstate "network down -> blue blink"
					fi
					;;
				*)
					if [ "$state" != down ]; then
						state=down
						state_blue_blink
						logger -t ledstate "network unavailable -> blue blink"
					fi
					;;
			esac
		fi
		sleep 3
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
	*) run ;;
esac
LEDSCRIPT
chmod +x package/base-files/files/usr/sbin/ledstate.sh

cat > package/base-files/files/etc/rc.local << 'RCLOCAL'
#!/bin/sh
# JDCloud RE-CP-02: 启动 LED 状态守护 (网络 OK -> 绿常亮, 波动 -> 绿闪, 不通 -> 蓝闪)
[ -x /usr/sbin/ledstate.sh ] && /usr/sbin/ledstate.sh start >/dev/null 2>&1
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
