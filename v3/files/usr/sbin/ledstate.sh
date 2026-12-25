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

# v3.20: 上行可能是 wan 网线，也可能是 wwan (WiFi STA)。按“当前默认路由”判断，
# 不再只看 wan 口载波（wwan 上网时 wan 载波=0，会被误判成 nolink=蓝常亮）。
# 从近到远逐级分类: 链路 -> IP/拨号 -> 网关 -> 外网 -> DNS
classify() {
	def=$(ip route 2>/dev/null | awk '$1 == "default" { print; exit }')
	if [ -n "$def" ]; then
		gw=$(echo "$def" | awk '{ print $3 }')
		[ -n "$gw" ] || { echo noip; return; }
		ping -c 1 -W 2 -q "$gw" >/dev/null 2>&1 || { echo nogw; return; }
		ping -c 1 -W 2 -q "$TARGET" >/dev/null 2>&1 || { echo noinet; return; }
		nslookup www.baidu.com 127.0.0.1 >/dev/null 2>&1 || { echo noinet; return; }
		echo ok
		return
	fi

	# 没有默认路由: 有链路但没拿到 IP/没拨上号 -> noip; 完全没有链路 -> nolink
	link=0
	[ "$(cat /sys/class/net/wan/carrier 2>/dev/null)" = "1" ] && link=1
	for i in $(iw dev 2>/dev/null | awk '$1 == "Interface" { print $2 }'); do
		iw dev "$i" link 2>/dev/null | grep -q 'Connected to' && { link=1; break; }
	done
	if [ "$link" = "1" ]; then echo noip; else echo nolink; fi
}

run() {
	# 刚进用户态: 先蓝常亮 (系统 OK), 再按网络状态切
	led "$BLUE" 1; led "$GREEN" 0; led "$RED" 0
	sleep 2

	state=init
	fails=0
	lastsig=""
	while :; do
		# 官方 /etc/init.d/led 可能在启动后重设 trigger; 每轮强制回 none (软件闪灯)
		for _l in "$RED" "$BLUE" "$GREEN"; do [ -n "$_l" ] && echo none > "$_l/trigger" 2>/dev/null; done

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