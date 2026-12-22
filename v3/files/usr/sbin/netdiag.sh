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