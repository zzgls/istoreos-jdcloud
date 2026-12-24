#!/bin/sh
# v3.1 autoprov: detect internet + external storage (eMMC p4 ext4):
#   1) extroot: move /overlay onto the eMMC (ext4)  -> reboot
#   2) after reboot: install iStore (apk) automatically
# Runs from /etc/rc.local in background; loops every 30s until success.
# Test hook: create /tmp/force-online to skip the internet ping check.

LOG="logger -t autoprov"
DONE=/etc/jdcloud-v3/istore.done
FORCE=/tmp/force-online
DATA=/dev/mmcblk0p4

# auto-detect any ext4 partition on any mmcblk device (TF card may be mmcblk0 or mmcblk1,
# partition may be p1..pN).  block info format: /dev/mmcblk0p4: UUID="..." TYPE="ext4"
find_data() {
	for p in $(block info 2>/dev/null | sed -n 's/^\(\/dev\/mmcblk[0-9][0-9]*p[0-9][0-9]*\):.*TYPE="ext4".*/\1/p'); do
		[ -b "$p" ] || continue
		DATA="$p"
		return 0
	done
	return 1
}

online() {
	[ -f "$FORCE" ] && return 0
	# gateway -> public IP (223.5.5.5) reachable by ping
	ping -c 1 -W 2 -q 223.5.5.5 >/dev/null 2>&1
}

on_disk() {
	grep -q ' /overlay ext4 ' /proc/mounts 2>/dev/null
}

prepare_extroot() {
	find_data || return 1
	[ -b "$DATA" ] || return 1
	mkdir -p /mnt/data
	mountpoint -q /mnt/data || mount -t ext4 "$DATA" /mnt/data 2>/dev/null || return 1
	# discard any previous extroot content (so a factory reset also resets extras)
	rm -rf /mnt/data/upper /mnt/data/work
	# copy the current flash overlay into the disk partition
	cp -a /overlay/. /mnt/data/ 2>/dev/null || return 1
	sync
	idx=$(uci show fstab 2>/dev/null | grep "target='/mnt/mmcblk0p4'" | head -1 | cut -d. -f2 | cut -d= -f1)
	if [ -z "$idx" ]; then
		uci -q add fstab mount
		idx=$(uci show fstab 2>/dev/null | grep '\.@mount\[[0-9]*\]=mount' | tail -1 | cut -d. -f2 | cut -d= -f1)
	fi
	if [ -n "$idx" ]; then
		uci -q delete fstab.$idx.uuid
		uci -q set fstab.$idx.target='/overlay'
		uci -q set fstab.$idx.device="$DATA"
		uci -q set fstab.$idx.fstype='ext4'
		uci -q set fstab.$idx.options='rw,noatime'
		uci -q set fstab.$idx.enabled='1'
		uci -q commit fstab
	else
		return 1
	fi
	sync
	$LOG "extroot prepared on $DATA -> rebooting"
	sleep 1
	reboot
	return 0
}

install_istore() {
	[ -f "$DONE" ] && return 0
	if apk info -e luci-app-store >/dev/null 2>&1; then
		touch "$DONE"
		return 0
	fi
	# iStore apk repo signing key
	if [ ! -s /etc/apk/keys/istore-apk.pem ]; then
		wget -q -O /etc/apk/keys/istore-apk.pem https://istore.istoreos.com/repo-apk/istore-apk.pem || return 1
	fi
	# iStore apk repo
	grep -q 'repo-apk/all/store/packages.adb' /etc/apk/repositories.d/customfeeds.list 2>/dev/null || \
		echo 'https://istore.istoreos.com/repo-apk/all/store/packages.adb' >> /etc/apk/repositories.d/customfeeds.list
	apk update >/dev/null 2>&1
	apk add luci-app-store luci-lib-taskd luci-lib-xterm taskd >/dev/null 2>&1
	if apk info -e luci-app-store >/dev/null 2>&1; then
		touch "$DONE"
		$LOG "iStore installed (apk)"
		return 0
	fi
	$LOG "iStore install failed (will retry)"
	return 1
}

THEME_DONE=/etc/jdcloud-v3/argon.done
THEME_URLS="https://raw.githubusercontent.com/zzgls/istoreos-jdcloud/main/v3/extras/argon-theme.tar.gz https://cdn.jsdelivr.net/gh/zzgls/istoreos-jdcloud@main/v3/extras/argon-theme.tar.gz"

install_theme() {
	[ -f "$THEME_DONE" ] && return 0
	if [ -d /www/luci-static/argon ]; then
		touch "$THEME_DONE"
		return 0
	fi
	# theme deps (official feeds)
	apk add wget-ssl jsonfilter ucode-mod-math flock coreutils coreutils-timeout >/dev/null 2>&1
	for u in $THEME_URLS; do
		wget -q -O /tmp/argon-theme.tar.gz "$u" && break
	done
	[ -s /tmp/argon-theme.tar.gz ] || { $LOG "argon download failed"; return 1; }
	tar -xzf /tmp/argon-theme.tar.gz -C / || return 1
	rm -f /tmp/argon-theme.tar.gz
	uci -q set luci.main.mediaurlbase='/luci-static/argon'
	uci -q commit luci
	touch "$THEME_DONE"
	$LOG "argon theme installed"
	return 0
}

EXTRAS_DONE=/etc/jdcloud-v3/extras.done
EXTRAS_URLS="https://raw.githubusercontent.com/zzgls/istoreos-jdcloud/main/v3/extras/quickstart-extras.tar.gz https://cdn.jsdelivr.net/gh/zzgls/istoreos-jdcloud@main/v3/extras/quickstart-extras.tar.gz"

# 棣栭〉/缃戠粶鍚戝 = quickstart backend (locally built mipsel binary) + luci-app-quickstart + istorex
# 鏈嶅姟/缃戠粶瀛樺偍 = official-feed apps (samba4, ttyd, ddns, upnp, wol, hd-idle, nfs)
install_extras() {
	[ -f "$EXTRAS_DONE" ] && return 0
	if [ ! -x /usr/sbin/quickstart ]; then
		for u in $EXTRAS_URLS; do
			wget -q -O /tmp/quickstart-extras.tar.gz "$u" && break
		done
		[ -s /tmp/quickstart-extras.tar.gz ] || { $LOG "extras download failed"; return 1; }
		tar -xzf /tmp/quickstart-extras.tar.gz -C / || return 1
		rm -f /tmp/quickstart-extras.tar.gz
	fi
	apk add luci-app-samba4 luci-i18n-samba4-zh-cn samba4-server luci-app-ttyd luci-i18n-ttyd-zh-cn luci-app-ddns luci-i18n-ddns-zh-cn luci-app-upnp luci-i18n-upnp-zh-cn luci-app-wol luci-i18n-wol-zh-cn luci-app-hd-idle luci-i18n-hd-idle-zh-cn hd-idle ttyd nfs-kernel-server nfs-utils miniupnpd-nftables >/dev/null 2>&1
	# iStore nas_luci repo (diskman) + storage/raid/cpufreq/fan deps
	grep -q 'repo-apk/all/nas_luci/packages.adb' /etc/apk/repositories.d/customfeeds.list 2>/dev/null || \
		echo 'https://istore.istoreos.com/repo-apk/all/nas_luci/packages.adb' >> /etc/apk/repositories.d/customfeeds.list
	apk update >/dev/null 2>&1
	apk add mdadm luci-app-diskman ethtool coreutils-stat smartmontools parted >/dev/null 2>&1
	apk add kmod-fs-cifs cifsmount nfs-kernel-server-utils >/dev/null 2>&1
	/etc/init.d/cifs enable 2>/dev/null
	/etc/init.d/nfs enable 2>/dev/null
	[ -x /usr/sbin/ddnstod ] && ln -sf ddnstod /usr/sbin/ddnsto
	/etc/init.d/ddnsto enable 2>/dev/null
	apk add libstdcpp >/dev/null 2>&1
	/etc/init.d/mergerfs enable 2>/dev/null
	apk add kmod-ipt-conntrack >/dev/null 2>&1
	[ -f /usr/share/jdcloud-v3/apks/kmod-oaf.apk ] && apk add --allow-untrusted /usr/share/jdcloud-v3/apks/kmod-oaf.apk /usr/share/jdcloud-v3/apks/appfilter.apk >/dev/null 2>&1
	/etc/init.d/appfilter enable 2>/dev/null
	/etc/init.d/appfilter start 2>/dev/null
	modprobe oaf 2>/dev/null
	/etc/init.d/unishare enable 2>/dev/null
	/etc/init.d/unishare start 2>/dev/null
	/etc/init.d/webdav2 enable 2>/dev/null
	/etc/init.d/webdav2 start 2>/dev/null
	/etc/init.d/luci-fan enable 2>/dev/null
	uci -q set unishare.@global[0].enabled=1
	uci -q set webdav2.@global[0].enabled=1
	uci -q commit unishare
	uci -q commit webdav2
	/etc/init.d/quickstart enable 2>/dev/null
	/etc/init.d/quickstart start 2>/dev/null
	touch "$EXTRAS_DONE"
	$LOG "extras installed (quickstart/istorex + samba4/ttyd/ddns/upnp/wol/hd-idle/nfs)"
	return 0
}

DOCKER_DONE=/etc/jdcloud-v3/docker.done
DOCKER_URLS="https://raw.githubusercontent.com/zzgls/istoreos-jdcloud/main/v3/extras/docker-extras-1.tar.gz https://cdn.jsdelivr.net/gh/zzgls/istoreos-jdcloud@main/v3/extras/docker-extras-1.tar.gz"
DOCKER_URLS2="https://raw.githubusercontent.com/zzgls/istoreos-jdcloud/main/v3/extras/docker-extras-2.tar.gz https://cdn.jsdelivr.net/gh/zzgls/istoreos-jdcloud@main/v3/extras/docker-extras-2.tar.gz"
DOCKER_URLS3="https://raw.githubusercontent.com/zzgls/istoreos-jdcloud/main/v3/extras/docker-extras-3.tar.gz https://cdn.jsdelivr.net/gh/zzgls/istoreos-jdcloud@main/v3/extras/docker-extras-3.tar.gz"
DOCKER_URLS4="https://raw.githubusercontent.com/zzgls/istoreos-jdcloud/main/v3/extras/docker-extras-4.tar.gz https://cdn.jsdelivr.net/gh/zzgls/istoreos-jdcloud@main/v3/extras/docker-extras-4.tar.gz"

# docker (dockerd/docker-proxy mipsle self-built + containerd/runc/tini/docker apks),
# data_root on ext4 (/overlay/docker-root) for overlay2, iptables off (25.12 has no iptables pkg)
install_docker() {
	[ -f "$DOCKER_DONE" ] && return 0
	if [ ! -x /usr/bin/dockerd ]; then
		for u in $DOCKER_URLS; do wget -q -O /tmp/docker-extras-1.tar.gz "$u" && break; done
		for u in $DOCKER_URLS2; do wget -q -O /tmp/docker-extras-2.tar.gz "$u" && break; done
		for u in $DOCKER_URLS3; do wget -q -O /tmp/docker-extras-3.tar.gz "$u" && break; done
		for u in $DOCKER_URLS4; do wget -q -O /tmp/docker-extras-4.tar.gz "$u" && break; done
		[ -s /tmp/docker-extras-1.tar.gz ] && [ -s /tmp/docker-extras-2.tar.gz ] && [ -s /tmp/docker-extras-3.tar.gz ] && [ -s /tmp/docker-extras-4.tar.gz ] || { $LOG "docker download failed"; return 1; }
		tar -xzf /tmp/docker-extras-1.tar.gz -C / || return 1
		tar -xzf /tmp/docker-extras-2.tar.gz -C / || return 1
		tar -xzf /tmp/docker-extras-3.tar.gz -C / || return 1
		tar -xzf /tmp/docker-extras-4.tar.gz -C / || return 1
		rm -f /tmp/docker-extras-*.tar.gz
	fi
	apk add libseccomp >/dev/null 2>&1
	apk add --allow-untrusted /usr/share/jdcloud-v3/docker-apks/tini.apk /usr/share/jdcloud-v3/docker-apks/runc.apk /usr/share/jdcloud-v3/docker-apks/containerd.apk /usr/share/jdcloud-v3/docker-apks/docker.apk >/dev/null 2>&1
	apk add --allow-untrusted /usr/share/jdcloud-v3/docker-apks/dockerd-27.3.1-r2.apk >/dev/null 2>&1
	chmod 755 /usr/bin/dockerd /usr/bin/docker-proxy 2>/dev/null
	grep -q 'repo-apk/all/meta/packages.adb' /etc/apk/repositories.d/customfeeds.list 2>/dev/null || echo 'https://istore.istoreos.com/repo-apk/all/meta/packages.adb' >> /etc/apk/repositories.d/customfeeds.list
	apk update >/dev/null 2>&1
	apk add luci-app-dockergo >/dev/null 2>&1
	uci -q set dockerd.globals.data_root='/overlay/docker-root'
	uci -q set dockerd.globals.iptables='0'
	uci -q commit dockerd
	mkdir -p /overlay/docker-root
	/etc/init.d/dockerd enable 2>/dev/null
	/etc/init.d/dockerd start 2>/dev/null
	touch "$DOCKER_DONE"
	$LOG "docker installed"
	return 0
}

loop() {
	while :; do
		# v3.15: 挂载硬盘(extroot)是固件自带功能, 不依赖网络 —— 开机即自动挂载
		if ! on_disk; then
			prepare_extroot && exit 0
		fi
		# iStore 相关: 等网络正常后再下载安装到 TF 卡 overlay
		if online; then
			install_istore && install_theme && install_extras && install_docker && exit 0
		fi
		sleep 30
	done
}

case "$1" in
	start)
		[ -f /var/run/autoprov.pid ] && kill -0 "$(cat /var/run/autoprov.pid 2>/dev/null)" 2>/dev/null && exit 0
		loop >/dev/null 2>&1 &
		echo $! > /var/run/autoprov.pid
		;;
	stop)
		[ -f /var/run/autoprov.pid ] && kill "$(cat /var/run/autoprov.pid 2>/dev/null)" 2>/dev/null
		rm -f /var/run/autoprov.pid
		;;
	*)	loop ;;
esac
