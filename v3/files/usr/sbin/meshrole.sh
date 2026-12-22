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
