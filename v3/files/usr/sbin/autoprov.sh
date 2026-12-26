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

# v3.27: iStore 官方 repo 没有 mipsel_24kc 的架构 feed
#   https://istore.istoreos.com/repo-apk/mipsel_24kc/isfeeds.conf -> 404
# 所以 iStore 商店的“安装”按钮（is-opkg install app-meta-xxx -> update() 拉
# ${ARCH}/isfeeds.conf）会失败。这里用 OpenWrt 官方 mipsel_24kc 源（TUNA）
# 生成一份本地 arch feed 配置，并给 is-opkg 打上“拉不到就回退本地”的补丁。
fix_istore_arch() {
	[ -x /bin/is-opkg ] || return 0
	mkdir -p /etc/jdcloud-v3/istore-arch
	[ -s /etc/jdcloud-v3/istore-arch/isfeeds.mipsel_24kc ] || \
		sed 's#^#repository #' /etc/apk/repositories.d/distfeeds.list > /etc/jdcloud-v3/istore-arch/isfeeds.mipsel_24kc
	[ -s /etc/jdcloud-v3/istore-arch/archlist.mipsel_24kc ] || \
		echo mipsel_24kc > /etc/jdcloud-v3/istore-arch/archlist.mipsel_24kc
	grep -q 'istore-arch' /bin/is-opkg 2>/dev/null && return 0
	awk '
/\$\{ARCH\}\/isfeeds\.conf/ {
  print "          { fcurl --no-progress-meter -o ${IS_ROOT}/var/tmp/arch.conf \"${FEEDS_SERVER}/${ARCH}/isfeeds.conf\" || cp /etc/jdcloud-v3/istore-arch/isfeeds.${ARCH} ${IS_ROOT}/var/tmp/arch.conf; } && \\"
  next
}
/\$\{ARCH\}\/archlist\.conf/ {
  print "          { fcurl --no-progress-meter -o ${IS_ROOT}/etc/arch \"${FEEDS_SERVER}/${ARCH}/archlist.conf\" || cp /etc/jdcloud-v3/istore-arch/archlist.${ARCH} ${IS_ROOT}/etc/arch; } || \\"
  next
}
{ print }
' /bin/is-opkg > /tmp/is-opkg.new 2>/dev/null || return 0
	[ -s /tmp/is-opkg.new ] && chmod 755 /tmp/is-opkg.new && mv /tmp/is-opkg.new /bin/is-opkg
	return 0
}

install_istore() {
	if [ -f "$DONE" ]; then
		fix_istore_arch
		return 0
	fi
	if apk info -e luci-app-store >/dev/null 2>&1; then
		fix_istore_arch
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
		fix_istore_arch
		touch "$DONE"
		$LOG "iStore installed (apk)"
		return 0
	fi
	$LOG "iStore install failed (will retry)"
	return 1
}

# ===== v3.16: single iStore extras package (GitHub primary, Gitee split-parts fallback) =====
PKG_DONE=/etc/jdcloud-v3/extras-package.done
EXTRAS_DONE=/etc/jdcloud-v3/extras.done
DOCKER_DONE=/etc/jdcloud-v3/docker.done

# one consolidated package = argon-theme + quickstart-extras + docker-extras 1..4
# sha256 of istore-extras.tar.gz; GitHub hosts the single file, Gitee hosts it split
# into two <100MB parts (Gitee 100MB attachment cap) which we rejoin + verify.
PKG_SHA=741651f838567d2d039af3fda6eaa6e93b85c407ed9bacf0097ec100b8b5ce1f
PKG_GH="https://github.com/zzgls/istoreos-jdcloud/releases/download/istore-extras/istore-extras.tar.gz"
PKG_GITEE1="https://gitee.com/wobashimayun/istoreos-jdcloud/releases/download/istore-extras/istore-extras.tar.gz.001"
PKG_GITEE2="https://gitee.com/wobashimayun/istoreos-jdcloud/releases/download/istore-extras/istore-extras.tar.gz.002"

# stage on disk (TF card /overlay) not /tmp — the package is ~105MB and /tmp (tmpfs)
# is only ~half of RAM; downloading+unpacking there could OOM.
PKG_STAGE=/overlay/istore-stage

fetch_package() {
	[ -f "$PKG_DONE" ] && return 0
	f=/tmp/istore-extras.tar.gz
	ok=0
	# primary: GitHub single archive, bounded by a ~30s budget.
	# GitHub release downloads crawl from mainland CN (~10KB/s); a plain wget
	# would dribble for hours and never trip --timeout (which only fires on no
	# data). Run it in background; if not done within the budget, kill it and
	# fall through to the fast Gitee mirror.
	rm -f "$f"
	wget -q --timeout=25 -O "$f" "$PKG_GH" 2>/dev/null &
	gp=$!
	t=0
	while kill -0 "$gp" 2>/dev/null && [ "$t" -lt 30 ]; do
		sleep 3; t=$((t + 3))
	done
	if kill -0 "$gp" 2>/dev/null; then
		kill "$gp" 2>/dev/null; wait "$gp" 2>/dev/null; rm -f "$f"
	else
		wait "$gp" 2>/dev/null; [ -s "$f" ] && ok=1
	fi
	# fallback: Gitee two parts + rejoin
	if [ "$ok" != 1 ]; then
		rm -f "$f"
		wget -q --timeout=25 -O /tmp/ie.001 "$PKG_GITEE1" 2>/dev/null &&
		wget -q --timeout=25 -O /tmp/ie.002 "$PKG_GITEE2" 2>/dev/null &&
		cat /tmp/ie.001 /tmp/ie.002 > "$f" && rm -f /tmp/ie.001 /tmp/ie.002
		[ -s "$f" ] && ok=1
	fi
	[ "$ok" = 1 ] || { $LOG "extras package download failed"; return 1; }
	# verify integrity
	sum=$(sha256sum "$f" 2>/dev/null | cut -d' ' -f1)
	if [ "$sum" != "$PKG_SHA" ]; then
		$LOG "package sha256 mismatch ($sum)"
		rm -f "$f"
		return 1
	fi
	# unpack outer -> inner tarballs on disk, then each inner to /
	mkdir -p "$PKG_STAGE" || { rm -f "$f"; return 1; }
	tar -xzf "$f" -C "$PKG_STAGE" || { rm -f "$f"; rm -rf "$PKG_STAGE"; return 1; }
	rm -f "$f"
	for t in "$PKG_STAGE"/*.tar.gz; do
		[ -f "$t" ] || continue
		tar -xzf "$t" -C / || { $LOG "extract $t failed"; rm -rf "$PKG_STAGE"; return 1; }
		rm -f "$t"
	done
	rm -rf "$PKG_STAGE"
	touch "$PKG_DONE"
	$LOG "iStore extras package installed"
	return 0
}

# v3.16: patch luci-app-dockergo load_catalog() to cache the app catalog.
# Without this, every DockerGo page load synchronously curls the GitHub catalog
# (--max-time 20) which blocks ~20s when GitHub is unreachable from the device.
patch_dockergo_catalog() {
	f=/usr/lib/lua/luci/controller/dockergo.lua
	[ -f "$f" ] || return 0
	grep -q 'dockergo-catalog-cache' "$f" && return 0
	cat > /tmp/patch-dockergo.lua <<'LUAEOF'
-- v3.16 patch: add catalog caching to luci-app-dockergo load_catalog()
local f = "/usr/lib/lua/luci/controller/dockergo.lua"
local fh = io.open(f, "r")
if not fh then os.exit(0) end
local s = fh:read("*a")
fh:close()
if s:find("dockergo-catalog-cache", 1, true) then os.exit(0) end
local startMark = "local function load_catalog()"
local endMark = "\treturn catalog\nend"
local si = s:find(startMark, 1, true)
if not si then io.stderr:write("start marker not found\n"); os.exit(1) end
local es, ee = s:find(endMark, si, true)
if not es then io.stderr:write("end marker not found\n"); os.exit(1) end
local newFn = [==[local function load_catalog()
    -- dockergo-catalog-cache v3.16: cache catalog to avoid repeated slow GitHub fetch
    local CACHEF = "/tmp/dockergo-catalog.cache"
    local METAF = "/tmp/dockergo-catalog.meta"
    local _now = os.time()
    local _meta = fs.readfile(METAF) or ""
    local _st, _mts = _meta:match("^(%w+)%s+(%d+)")
    _mts = tonumber(_mts) or 0
    if _st == "ok" and (_now - _mts) < 3600 then
        local _cc = fs.readfile(CACHEF)
        local _pc = _cc and jsonc.parse(_cc)
        if _pc then return _pc end
    elseif _st == "fail" and (_now - _mts) < 300 then
        return nil, 503, "CATALOG_CACHED", "应用目录暂不可用（网络受限），请稍后再试"
    end
    local id = sys.uniqueid(16)
    local temporary_dir = id and ("/tmp/dockergo-catalog-" .. id)
    if not temporary_dir or not fs.mkdir(temporary_dir, "700") then
        return nil, 500, "CATALOG_DOWNLOAD_FAILED", "无法创建下载临时目录"
    end
    local temporary_path = temporary_dir .. "/apps.json"
    local function cleanup()
        fs.unlink(temporary_path)
        fs.rmdir(temporary_dir)
    end
    local command = "curl --fail --silent --show-error --location --max-redirs 5 " ..
        "--proto '=https' --proto-redir '=https' --connect-timeout 5 --max-time 8 " ..
        "--max-filesize 1048576 --header 'Cache-Control: no-cache, no-store' --output " ..
        require("luci.util").shellquote(temporary_path) .. " " ..
        require("luci.util").shellquote(CATALOG_SOURCE) .. " >/dev/null 2>&1"
    if sys.call(command) ~= 0 then
        cleanup()
        fs.writefile(METAF, "fail " .. _now)
        return nil, 503, "CATALOG_DOWNLOAD_FAILED", "无法从 CDN 获取应用目录，请检查设备网络或稍后刷新"
    end
    local contents = fs.readfile(temporary_path, CATALOG_MAX_BYTES + 1)
    cleanup()
    if not contents or #contents == 0 or #contents > CATALOG_MAX_BYTES then
        return nil, 502, "CATALOG_INVALID", "应用目录为空或超过 1 MiB"
    end
    local catalog = jsonc.parse(contents)
    local valid, message = valid_catalog(catalog)
    if not valid then
        return nil, 502, "CATALOG_INVALID", message
    end
    fs.writefile(CACHEF, contents)
    fs.writefile(METAF, "ok " .. _now)
    return catalog
end]==]
s = s:sub(1, si - 1) .. newFn .. s:sub(ee + 1)
local out = io.open(f, "w")
if not out then io.stderr:write("cannot write\n"); os.exit(1) end
out:write(s)
out:close()
io.stderr:write("dockergo catalog cache patched OK\n")
LUAEOF
	lua /tmp/patch-dockergo.lua >/dev/null 2>&1
	rm -f /tmp/patch-dockergo.lua
	return 0
}

# v3.20: the extras tarballs were built on Windows, so every member is stored
# with mode 0666 — binaries and init scripts lost their exec bit (quickstart
# never started -> the 首页 menu fell back to 状态; ddnsto/webdav2/unishare/
# nfs/cifs/mergerfs/luci-fan were never enabled). Restore the exec bits.
fix_extras_perms() {
	for f in /etc/init.d/*; do [ -f "$f" ] && chmod 755 "$f" 2>/dev/null; done
	for f in /usr/sbin/ddnstod /usr/sbin/quickstart /usr/sbin/webdav2 \
		/usr/bin/mergerfs /usr/bin/mergerfs-fusermount /sbin/mount.mergerfs \
		/usr/libexec/fan-control /usr/libexec/quickstart/auto_setup.sh \
		/usr/libexec/quickstart/dhcpvalid.sh /lib/fstab.d/mergerfs.sh; do
		[ -f "$f" ] && chmod 755 "$f" 2>/dev/null
	done
	[ -f /usr/sbin/ddnstod ] && ln -sf ddnstod /usr/sbin/ddnsto
	return 0
}

# v3.22: quickstart 0.18 exposes its HTTP API on the unix socket
# /var/run/quickstart/http.sock (no TCP 3038 anymore), but istore_backend.lua
# still dials 127.0.0.1:3038 -> every /cgi-bin/luci/istore/* call returned
# HTTP 500, so the quickstart home page stayed on spinners. Point it at the
# unix socket instead.
patch_istore_backend() {
	f=/usr/lib/lua/luci/controller/istore_backend.lua
	[ -f "$f" ] || return 0
	grep -q 'quickstart/http.sock' "$f" && return 0
	sed -i 's#local sock = nixio.connect("127.0.0.1", ISTOREOS_PORT)#local sock = nixio.socket("unix", "stream")\n  if sock then sock:connect("/var/run/quickstart/http.sock") end#' "$f"
	rm -f /tmp/luci-indexcache* 2>/dev/null
	return 0
}

start_extras_services() {
	# v3.22: quickstart home API needs bash (device list / disk status) and the
	# iproute2 `ip -json` (port list; busybox ip lacks -json). ip-tiny installs
	# /usr/libexec/ip-tiny, point /sbin/ip at it.
	[ -x /bin/bash ] || { apk update >/dev/null 2>&1; apk add bash >/dev/null 2>&1; }
	[ -x /usr/libexec/ip-tiny ] || { apk update >/dev/null 2>&1; apk add ip-tiny >/dev/null 2>&1; }
	[ -x /usr/libexec/ip-tiny ] && ln -sf /usr/libexec/ip-tiny /sbin/ip 2>/dev/null
	patch_istore_backend
	for s in cifs ddnsto mergerfs appfilter unishare luci-fan quickstart; do
		[ -x /etc/init.d/$s ] && /etc/init.d/$s enable 2>/dev/null
	done
	for s in appfilter unishare quickstart; do
		[ -x /etc/init.d/$s ] && /etc/init.d/$s start 2>/dev/null
	done
	# standalone webdav2 has no UI and binds :8888 like unishare's own webdav2
	# daemon -> crash loop. unishare provides WebDAV, so keep this one disabled.
	[ -x /etc/init.d/webdav2 ] && {
		/etc/init.d/webdav2 stop 2>/dev/null
		/etc/init.d/webdav2 disable 2>/dev/null
	}
	if [ "$(uci -q get webdav2.@global[0].enabled 2>/dev/null)" = "1" ]; then
		uci -q set webdav2.@global[0].enabled='0'
		uci -q commit webdav2
	fi
	# if quickstart started after LuCI built its menu cache, 首页 stays cached
	# as redirect_fallback (admin/status); drop the cache so the menu rebuilds.
	rm -f /tmp/luci-indexcache* 2>/dev/null
	return 0
}

# 首页/网络向导 = quickstart backend + luci-app-quickstart + istorex (from package)
# 服务/网络存储 = official-feed apps (samba4, ttyd, ddns, upnp, wol, hd-idle; 无 nfs, 见 disable_nfs_kmods)
install_extras() {
	[ -f "$EXTRAS_DONE" ] && return 0
	fetch_package || return 1
	fix_extras_perms
	# activate argon theme (files came from the package)
	uci -q set luci.main.mediaurlbase='/luci-static/argon'
	uci -q commit luci
	# theme deps + feed apps (official feeds)
	apk add wget-ssl jsonfilter ucode-mod-math flock coreutils coreutils-timeout luci-app-samba4 luci-i18n-samba4-zh-cn samba4-server luci-app-ttyd luci-i18n-ttyd-zh-cn luci-app-ddns luci-i18n-ddns-zh-cn luci-app-upnp luci-i18n-upnp-zh-cn luci-app-wol luci-i18n-wol-zh-cn luci-app-hd-idle luci-i18n-hd-idle-zh-cn hd-idle ttyd miniupnpd-nftables bash ip-tiny >/dev/null 2>&1
	# iStore nas_luci repo (diskman) + storage deps
	grep -q 'repo-apk/all/nas_luci/packages.adb' /etc/apk/repositories.d/customfeeds.list 2>/dev/null || \
		echo 'https://istore.istoreos.com/repo-apk/all/nas_luci/packages.adb' >> /etc/apk/repositories.d/customfeeds.list
	apk update >/dev/null 2>&1
	apk add mdadm luci-app-diskman ethtool coreutils-stat smartmontools parted >/dev/null 2>&1
	apk add kmod-fs-cifs cifsmount >/dev/null 2>&1
	apk add libstdcpp >/dev/null 2>&1
	apk add kmod-ipt-conntrack >/dev/null 2>&1
	# bundled apks (oaf / appfilter) from the package
	[ -f /usr/share/jdcloud-v3/apks/kmod-oaf.apk ] && apk add --allow-untrusted /usr/share/jdcloud-v3/apks/kmod-oaf.apk /usr/share/jdcloud-v3/apks/appfilter.apk >/dev/null 2>&1
	modprobe oaf 2>/dev/null
	uci -q set unishare.@global[0].enabled=1
	uci -q commit unishare
	start_extras_services
	touch "$EXTRAS_DONE"
	$LOG "extras installed (package + feed apps)"
	return 0
}

# docker (dockerd/docker-proxy from package + containerd/runc/tini/docker apks),
# data_root on ext4 (/overlay/docker-root) for overlay2, iptables off (25.12 has no iptables pkg)
install_docker() {
	[ -f "$DOCKER_DONE" ] && return 0
	fetch_package || return 1
	apk add libseccomp kmod-veth >/dev/null 2>&1
	apk add --allow-untrusted /usr/share/jdcloud-v3/docker-apks/tini.apk /usr/share/jdcloud-v3/docker-apks/runc.apk /usr/share/jdcloud-v3/docker-apks/containerd.apk /usr/share/jdcloud-v3/docker-apks/docker.apk >/dev/null 2>&1
	apk add --allow-untrusted /usr/share/jdcloud-v3/docker-apks/dockerd-27.3.1-r2.apk >/dev/null 2>&1
	chmod 755 /usr/bin/dockerd /usr/bin/docker-proxy 2>/dev/null
	# iStore meta repo (luci-app-dockergo)
	grep -q 'repo-apk/all/meta/packages.adb' /etc/apk/repositories.d/customfeeds.list 2>/dev/null || echo 'https://istore.istoreos.com/repo-apk/all/meta/packages.adb' >> /etc/apk/repositories.d/customfeeds.list
	apk update >/dev/null 2>&1
	apk add luci-app-dockergo >/dev/null 2>&1
	# v3.16: cache the dockergo catalog so the page stops blocking on GitHub
	patch_dockergo_catalog
	uci -q set dockerd.globals.data_root='/overlay/docker-root'
	uci -q set dockerd.globals.iptables='0'
	# v3.27: Docker Hub 直连不通 -> 走国内 registry mirrors（mipsle 镜像依然很少，但至少能拉）
	uci -q del_list dockerd.globals.registry_mirrors='https://docker.1ms.run' 2>/dev/null
	uci -q del_list dockerd.globals.registry_mirrors='https://docker.m.daocloud.io' 2>/dev/null
	uci -q add_list dockerd.globals.registry_mirrors='https://docker.1ms.run'
	uci -q add_list dockerd.globals.registry_mirrors='https://docker.m.daocloud.io'
	uci -q commit dockerd
	mkdir -p /overlay/docker-root
	# the dockerd apk ships its init script without the exec bit; ensure it runs
	chmod +x /etc/init.d/dockerd /etc/init.d/containerd 2>/dev/null
	/etc/init.d/dockerd enable 2>/dev/null
	/etc/init.d/dockerd start 2>/dev/null
	touch "$DOCKER_DONE"
	$LOG "docker installed"
	return 0
}

# v3.16: downloads.openwrt.org 在国内慢/不可达，官方 apk 源切到清华 TUNA 镜像
# （仅替换域名、保留原路径与 kmods 哈希，比构建期硬编码更稳；海外用户可自行改回）
use_fast_apk_mirror() {
	grep -q 'mirrors.tuna.tsinghua.edu.cn' /etc/apk/repositories.d/distfeeds.list 2>/dev/null && return 0
	sed -i 's#https://downloads.openwrt.org#https://mirrors.tuna.tsinghua.edu.cn/openwrt#g' \
		/etc/apk/repositories.d/distfeeds.list 2>/dev/null
}

# v3.24: 首次 provision 的 apk 重负载阶段偶发挂死/重启后, kmod 可能被写坏
# (0 字节) -> kmodloader 加载失败, wifi 全无, autoprov 一直等不到 online。
# 这里在检测不到无线接口时, 手动按依赖顺序 insmod 把 wifi 拉起来。
ensure_wifi_modules() {
	iw dev 2>/dev/null | grep -q Interface && return 0
	for m in compat cfg80211 mac80211 mt76 mt76-connac-lib hwmon mt7915e; do
		[ -f /lib/modules/6.12.94/$m.ko ] && insmod /lib/modules/6.12.94/$m.ko 2>/dev/null
	done
	[ -x /usr/sbin/wifi ] && wifi up >/dev/null 2>&1
	return 0
}

# v3.24: 给重负载的 provisioning 阶段留内存余量: 在 eMMC extroot 上建 512M swap
ensure_swap() {
	[ -f /overlay/swapfile ] || {
		dd if=/dev/zero of=/overlay/swapfile bs=1M count=512 2>/dev/null
		chmod 600 /overlay/swapfile
		mkswap /overlay/swapfile >/dev/null 2>&1
	}
	grep -q '/overlay/swapfile' /proc/swaps || swapon /overlay/swapfile 2>/dev/null
	return 0
}

# v3.25: OpenWrt 上游 bug (openwrt/openwrt#25747): ramips/mt7621 的 MIPS 模块
# 加载器会选到 256MiB 跳转窗口之外的 PLT -> 加载 sunrpc (kmod-fs-nfs-common)
# 时内核 paging fault -> RCU stall -> 整机卡死。这里不再安装 NFS 服务端包,
# 并把遗留的 nfs modules.d 条目移出 /etc/modules.d, 避免自动加载 sunrpc。
disable_nfs_kmods() {
	mkdir -p /etc/modules.d-off 2>/dev/null
	for f in 30-fs-nfs-common 40-fs-nfs 20-fs-exportfs; do
		[ -f /etc/modules.d/$f ] && mv /etc/modules.d/$f /etc/modules.d-off/ 2>/dev/null
	done
	return 0
}

# v3.24: syslog 落到 extroot, 万一再次挂死/重启能留下崩溃前的日志
enable_persistent_log() {
	[ "$(uci -q get system.@system[0].log_file)" = '/overlay/log/messages' ] && return 0
	mkdir -p /overlay/log
	uci -q set system.@system[0].log_file='/overlay/log/messages'
	uci -q commit system
	/etc/init.d/log restart 2>/dev/null
	return 0
}

loop() {
	while :; do
		# v3.15: 挂载硬盘(extroot)是固件自带功能, 不依赖网络 —— 开机即自动挂载
		if ! on_disk; then
			prepare_extroot && exit 0
		fi
		ensure_swap
		ensure_wifi_modules
		disable_nfs_kmods
		# v3.26: a crash during apk can leave 0-byte /etc/modules.d entries;
		# kmodloader aborts on the first failure -> batman-adv (bat0/mesh) never loads.
		for f in /etc/modules.d/*; do
			[ -f "$f" ] && [ ! -s "$f" ] && mv "$f" /etc/modules.d-off/ 2>/dev/null
		done
		lsmod | grep -q '^batman_adv' || modprobe batman-adv 2>/dev/null
		enable_persistent_log
		# iStore 相关: 等网络正常后再下载安装到 TF 卡 overlay
		if online; then
			use_fast_apk_mirror
			# v3.20: repair extras exec bits + restart their services every boot
			# (also fixes devices provisioned with v3.19 or earlier)
			fix_extras_perms
			start_extras_services
			install_istore && install_extras && install_docker && exit 0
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
	*) loop ;;
esac