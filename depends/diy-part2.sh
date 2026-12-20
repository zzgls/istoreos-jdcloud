#!/bin/bash
#================================================================
# DIY Part 2 - 鍦?make defconfig 涔嬪墠鎵ц
# 鐩爣璁惧: JDCloud RE-CP-02 (浜笢浜戞棤绾垮疂 椴佺彮)
#
# 涓婃父 istoreos-24.10 宸茶嚜甯︼紙鏃犻渶鍐欏叆锛?
#   - target/linux/ramips/dts/mt7621_jdcloud_re-cp-02.dts
#     (gmac1=wan 鐙珛PHY, switch lan1-3; Factory 鍒嗗尯 nvmem 鑷姩璇?MAC/鏍″噯)
#   - mt7621.mk 鐨?Device/jdcloud_re-cp-02
#     (IMAGE_SIZE 16000k; DEVICE_PACKAGES: kmod-mt7915-firmware kmod-mmc-mtk)
#
# 鏈剼鏈ˉ鍏?
#   1. 02_network 缃戝彛瀹氫箟 (鏍囧噯 WAN+LAN: lan1 lan2 lan3 + wan)
#   2. 榛樿 LAN IP -> 192.168.100.1
#   3. .config 璁惧琛屼笌涓婚
#================================================================
set -e

echo "===== DIY Part 2 寮€濮?(JDCloud RE-CP-02) ====="

# ===== 纭 Argon 涓婚宸茶 feeds 鍔犺浇 =====
echo "妫€鏌?Argon 涓婚..."
if [ -d "feeds/kenzok8/luci-theme-argon" ] || [ -d "feeds/argon_theme" ]; then
    echo "Argon 涓婚 feed 宸插姞杞?
else
    echo "璀﹀憡: Argon 涓婚 feed 鏈壘鍒帮紝灏濊瘯鐩存帴鍏嬮殕..."
    if [ ! -d "package/luci/themes/luci-theme-argon" ]; then
        git clone --depth 1 https://github.com/jerrykuku/luci-theme-argon.git \
            package/luci/themes/luci-theme-argon 2>/dev/null || true
    fi
    if [ ! -d "package/luci/applications/luci-app-argon-config" ]; then
        git clone --depth 1 https://github.com/jerrykuku/luci-app-argon-config.git \
            package/luci/applications/luci-app-argon-config 2>/dev/null || true
    fi
fi

# ===== 鏍稿涓婃父璁惧鏀寔 =====
echo "鏍稿 RE-CP-02 璁惧鏀寔 (搴斿凡鍦ㄤ笂娓?..."
DTS_FILE="target/linux/ramips/dts/mt7621_jdcloud_re-cp-02.dts"
if [ -f "$DTS_FILE" ]; then
    echo "[OK] DTS 宸插瓨鍦? $DTS_FILE"
else
    echo "[WARN] 鏈壘鍒?DTS: $DTS_FILE"
fi
MK_FILE="target/linux/ramips/image/mt7621.mk"
if grep -q "jdcloud_re-cp-02" "$MK_FILE" 2>/dev/null; then
    echo "[OK] mt7621.mk 宸插寘鍚?jdcloud_re-cp-02 璁惧瀹氫箟"
else
    echo "[WARN] mt7621.mk 缂哄皯 jdcloud_re-cp-02 璁惧瀹氫箟"
fi

# ===== eMMC 鐗堥瞾鐝惎鍔ㄤ慨澶? DEVICE_PACKAGES 鎹㈢敤涓婃父 SD 椹卞姩 =====
# istoreos-24.10 鐨?mt7621.mk 缁?re-cp-02 閰嶇殑鏄?kmod-mmc-mtk (涓嬫父椹卞姩),
# eMMC 鐗堥瞾鐝埛鍏ュ悗鏃犳硶鍚姩 (鎭╁北 tid-8449025 瀹炴祴; openwrt commit 0764e30
# 璇存槑 kmod-sdhci-mt7620 涓?kmod-mmc-mtk 鍐茬獊, 鍓嶈€呬负涓婃父瀹炵幇)銆?# 鎶婅澶囧畾涔夐噷鐨?kmod-mmc-mtk 鏇挎崲涓?kmod-sdhci-mt7620銆?if [ -f "$MK_FILE" ]; then
    echo "淇ˉ mt7621.mk: kmod-mmc-mtk -> kmod-sdhci-mt7620 (eMMC 鐗堝惎鍔ㄤ慨澶?..."
    sed -i '/define Device\/jdcloud_re-cp-02/,/endef/ s/kmod-mmc-mtk/kmod-sdhci-mt7620/' "$MK_FILE"
    grep -A6 "define Device/jdcloud_re-cp-02" "$MK_FILE" | grep "DEVICE_PACKAGES" || true
fi

# ===== uci-defaults 棣栧惎缃戠粶閰嶇疆淇濋櫓 (LAN 192.168.100.1 + DHCP, 骞傜瓑) =====
echo "鍐欏叆 uci-defaults 99-jdcloud-defaults..."
mkdir -p package/base-files/files/etc/uci-defaults
cat > package/base-files/files/etc/uci-defaults/99-jdcloud-defaults << 'EOF'
#!/bin/sh
# JDCloud RE-CP-02 (浜笢浜戦瞾鐝? 棣栧惎榛樿閰嶇疆淇濋櫓 鈥?骞傜瓑, 鍙畨鍏ㄩ噸澶嶆墽琛?# LAN: 192.168.100.1/24 + DHCP 鏈嶅姟; 涓嶈鐩栧凡鏈夊悎娉曢厤缃?uci -q get network.lan >/dev/null 2>&1 || {
    uci set network.lan=interface
    uci set network.lan.proto='static'
}
uci set network.lan.ipaddr='192.168.100.1'
uci set network.lan.netmask='255.255.255.0'
uci -q set network.lan.gateway='192.168.100.1'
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

# ===== 娉ㄥ叆 02_network: 鏍囧噯 WAN+LAN =====
# RE-CP-02 鍙ｄ綅: lan1/lan2/lan3 = 浜ゆ崲鏈哄彛1-3, wan = gmac1 鐙珛 PHY (ethphy4)
# 娉ㄦ剰: dtsi 涓?port@4 榛樿 disabled, 涓嶅瓨鍦?lan4, 蹇呴』鏄惧紡鎸囧畾 (涓嶈兘璧伴粯璁ゅ垎鏀?
# MAC 鏃犻渶澶勭悊: DTS 宸查€氳繃 nvmem 浠?Factory 鍒嗗尯璇诲彇 (gmac0/gmac1 鍚勪竴涓?
BOARD_NETWORK_FILE="target/linux/ramips/mt7621/base-files/etc/board.d/02_network"
if [ -f "$BOARD_NETWORK_FILE" ]; then
    echo "娉ㄥ叆 RE-CP-02 鍒?02_network..."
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
            print("02_network 娉ㄥ叆瀹屾垚")
for line in p.read_text().splitlines():
    if "re-cp-02" in line or '"lan1 lan2 lan3"' in line:
        print("  " + line.strip())
PY
fi

# ===== 纭繚鍏抽敭閰嶇疆椤瑰啓鍏?.config =====
echo "纭繚鍏抽敭閰嶇疆椤?.."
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

# ===== 榛樿 LAN IP -> 192.168.100.1 (iStoreOS 鎯緥, 閬垮厤涓庡厜鐚?192.168.1.x 鍐茬獊) =====
echo "璁剧疆榛樿 LAN IP 涓?192.168.100.1..."
if [ -f package/base-files/files/bin/config_generate ]; then
    sed -i 's/192\.168\.1\.1/192.168.100.1/g' package/base-files/files/bin/config_generate
fi
if [ -d package/istoreos-files ]; then
    grep -rl '192\.168\.1\.1' package/istoreos-files 2>/dev/null | while read -r f; do
        sed -i 's/192\.168\.1\.1/192.168.100.1/g' "$f"
    done
fi

# ===== 鏄剧ず鏈€缁堥厤缃憳瑕?=====
echo "===== 閰嶇疆鎽樿 ====="
echo "鐩爣骞冲彴: ramips/mt7621"
echo "鐩爣璁惧: jdcloud_re-cp-02 (JDCloud RE-CP-02 椴佺彮)"
echo "婧愮爜鍒嗘敮: $ISTOREOS_BRANCH"
echo "涓婚: Argon"
echo "缃戠粶: 鏍囧噯 WAN+LAN (wan=DHCP, lan1-3=妗ユ帴)"
echo "璺敱鍣?IP: 192.168.100.1"
echo "绠＄悊鍛樺瘑鐮? 鏃犻璁?(棣栨鐧诲綍鑷璁剧疆)"
echo "鍥轰欢鐩爣: < 15.5MB (16MB flash)"

echo "===== DIY Part 2 瀹屾垚 ====="
