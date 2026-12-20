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
