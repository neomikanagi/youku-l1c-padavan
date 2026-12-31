#!/bin/sh
# singbox.sh start|stop|restart|reload|status
#
# sing-box only owns the TUN device. LAN traffic is steered into it here, with a
# firewall mark and a routing table: sing-box's own auto_route needs rule types
# that came after Linux 3.4, and an old kernel ignores them without an error.

BIN=/usr/bin/sing-box
CONF=/etc/storage/singbox/config.json
RUN=/tmp/singbox
PIDFILE=/var/run/singbox.pid
DNS_ON=/var/run/singbox.dns       # while it exists, dnsmasq asks sing-box (rc/services_ex.c)
STATE=/tmp/sbstate.txt              # shown on the web page
LOCK=/var/run/singbox.lock
DNS_PORT_HEX=14D7                 # 5335
LAN=br0
MARK=0x20000000/0x20000000
TABLE=233
PREF=8000
CHAIN=singbox

# Never proxied. 198.18.0.0/15 is left out: sing-box uses it for fake-ip.
PRIVATE4="0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/4 240.0.0.0/4"
PRIVATE6="::1/128 fc00::/7 fe80::/10 ff00::/8"

say() {
	logger -t singbox "$*"
	echo "$(date '+%m-%d %H:%M:%S')  $*" | tr -d '<>&' > "$STATE"
}

running() { [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; }

have_ip6() { [ -f "$RUN/ip6" ] && [ -d /proc/sys/net/ipv6 ]; }

# add_once <iptables> <table> <chain> <rule...>
add_once() {
	local c="$1" t="$2" ch="$3"; shift 3
	$c -t "$t" -C "$ch" "$@" 2>/dev/null || $c -t "$t" -I "$ch" "$@"
}

del_all() {
	local c="$1" t="$2" ch="$3"; shift 3
	while $c -t "$t" -D "$ch" "$@" 2>/dev/null; do :; done
}

# mark_clients <iptables> <4|6>: which LAN devices are proxied
mark_clients() {
	local c="$1" v="$2" mode list i act
	mode=$(nvram get singbox_lan_mode)
	list=$(nvram get singbox_lan_list | tr -s ' ,;\r\n' ' ')
	case "$mode" in
		1) act="MARK --set-xmark $MARK" ;;
		2) act="RETURN" ;;
		*) list="" ;;
	esac
	for i in $list; do
		case "$i" in
			??:??:??:??:??:??) $c -t mangle -A $CHAIN -m mac --mac-source "$i" -j $act ;;
			*:*) [ "$v" = 6 ] && $c -t mangle -A $CHAIN -s "$i" -j $act ;;
			*)   [ "$v" = 4 ] && $c -t mangle -A $CHAIN -s "$i" -j $act ;;
		esac
	done
	[ "$mode" = 1 ] || $c -t mangle -A $CHAIN -j MARK --set-xmark $MARK
}

rules_one() {
	local c="$1" v="$2" tun="$3" nets="$4" n
	$c -t mangle -N $CHAIN 2>/dev/null
	$c -t mangle -F $CHAIN
	# Answers of a LAN server to the outside (port forwarding) keep going out directly.
	$c -t mangle -A $CHAIN -m conntrack --ctdir REPLY -j RETURN
	for n in $nets; do $c -t mangle -A $CHAIN -d "$n" -j RETURN; done
	mark_clients "$c" "$v"
	# The firmware's own WireGuard client restores marks from the connection after this
	# chain. Without the mark there too it would clear it, and the traffic go out unproxied.
	$c -t mangle -A $CHAIN -m mark --mark $MARK -j CONNMARK --set-xmark $MARK
	add_once "$c" mangle PREROUTING -i $LAN -j $CHAIN
	add_once "$c" filter FORWARD -i "$tun" -j ACCEPT
	add_once "$c" filter FORWARD -o "$tun" -j ACCEPT
	add_once "$c" filter INPUT -i "$tun" -j ACCEPT
	ip -$v rule show | grep -q "lookup $TABLE" || ip -$v rule add fwmark $MARK table $TABLE pref $PREF
	# If sing-box dies its route goes with the device; this one then stops the traffic
	# instead of letting it out unproxied.
	ip -$v route replace unreachable default metric 4000 table $TABLE 2>/dev/null
	ip -$v route replace default dev "$tun" metric 10 table $TABLE 2>/dev/null
}

rules_on() {
	local tun
	tun=$(cat "$RUN/tun" 2>/dev/null)
	[ -n "$tun" ] || return 1
	if [ -d "/sys/class/net/$tun" ]; then
		echo 0 > "/proc/sys/net/ipv4/conf/$tun/rp_filter"
	else
		# Firewall rebuilt while sing-box is being restarted: keep the traffic stopped.
		[ -f "$RUN/on" ] || return 1
	fi
	modprobe -q iptable_mangle 2>/dev/null
	rules_one iptables 4 "$tun" "$PRIVATE4"
	have_ip6 && modprobe -q ip6table_mangle 2>/dev/null
	have_ip6 && rules_one ip6tables 6 "$tun" "$PRIVATE6"
	ip route flush cache 2>/dev/null
	touch "$RUN/on"
}

# sing-box adds an IPv6 rule for its device and leaves it behind when it crashes
drop_own_rule() {
	[ -n "$1" ] || return
	while ip -6 rule del oif "$1" 2>/dev/null; do :; done
}

rules_off() {
	local c v tun
	tun=$(cat "$RUN/tun" 2>/dev/null)
	rm -f "$RUN/on"
	for v in 4 6; do
		c=iptables; [ $v = 6 ] && c=ip6tables
		[ $v = 6 ] && [ ! -d /proc/sys/net/ipv6 ] && continue
		del_all $c mangle PREROUTING -i $LAN -j $CHAIN
		$c -t mangle -F $CHAIN 2>/dev/null
		$c -t mangle -X $CHAIN 2>/dev/null
		if [ -n "$tun" ]; then
			del_all $c filter FORWARD -i "$tun" -j ACCEPT
			del_all $c filter FORWARD -o "$tun" -j ACCEPT
			del_all $c filter INPUT -i "$tun" -j ACCEPT
		fi
		while ip -$v rule del pref $PREF 2>/dev/null; do :; done
		ip -$v route flush table $TABLE 2>/dev/null
	done
	drop_own_rule "$tun"
	ip route flush cache 2>/dev/null
}

locked() { ( flock 9; "$@" ) 9> "$LOCK"; }

dns_on() {
	[ -f "$DNS_ON" ] && return
	touch "$DNS_ON"
	restart_dhcpd
}

dns_off() {
	[ -f "$DNS_ON" ] || return
	rm -f "$DNS_ON"
	restart_dhcpd
}

undo() {
	locked rules_off
	dns_off
}

# The config that runs: the saved one, minus what this kernel or build cannot do.
prepare() {
	mkdir -p "$RUN"
	chmod 700 "$RUN"
	if [ ! -s "$CONF" ]; then say "没有配置：先在网页里填好并应用"; return 1; fi
	if grep -q 'server\.example\.com' "$CONF"; then say "还没填节点：配置里的 server.example.com 要换成你的服务器"; return 1; fi
	sed -r -e 's/("(auto_route|auto_redirect|strict_route)"[[:space:]]*:[[:space:]]*)true/\1false/g' \
		-e 's/("stack"[[:space:]]*:[[:space:]]*)"(gvisor|mixed)"/\1"system"/g' "$CONF" > "$RUN/config.json"
	if ! grep -qE '"type"[[:space:]]*:[[:space:]]*"tun"' "$RUN/config.json"; then say "配置里没有 tun 入站"; return 1; fi
	sed -n -r 's/.*"interface_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$RUN/config.json" | head -n 1 > "$RUN/tun"
	[ -s "$RUN/tun" ] || echo tun0 > "$RUN/tun"
	if ! "$BIN" check --disable-color -D "$RUN" -c "$RUN/config.json" > "$RUN/check.log" 2>&1; then
		say "配置有误：$(tail -n 2 "$RUN/check.log" | tr '\n' ' ' | cut -c1-600)"
		return 1
	fi
}

wait_clock() { # TLS and Reality fail with a wrong clock; there is no battery-backed one
	local n=0
	while [ "$(date +%Y)" -lt 2026 ] && [ $n -lt 60 ]; do
		[ $n = 0 ] && say "等待网络对时"
		sleep 2; n=$((n + 1))
	done
}

supervise() {
	local core="" tun n t0 fails=0
	trap 'kill $core 2>/dev/null; wait $core 2>/dev/null; undo; rm -f "$PIDFILE"; exit 0' TERM INT
	say "正在启动"
	wait_clock
	if ! prepare; then undo; rm -f "$PIDFILE"; exit 1; fi
	tun=$(cat "$RUN/tun")
	ulimit -n 8192 2>/dev/null
	export GOGC=50 GOMEMLIMIT="$(awk '/^MemTotal/{print int($2/1024*0.36)}' /proc/meminfo)MiB"
	rm -f "$RUN/log"; mknod "$RUN/log" p
	# rc creates it only in builds with OpenVPN
	[ -c /dev/net/tun ] || { mkdir -p /dev/net; mknod /dev/net/tun c 10 200; }
	while :; do
		t0=$(cut -d. -f1 /proc/uptime)
		logger -t sing-box < "$RUN/log" &
		"$BIN" run --disable-color -D "$RUN" -c "$RUN/config.json" > "$RUN/log" 2>&1 &
		core=$!
		n=0
		while [ $n -lt 90 ] && kill -0 $core 2>/dev/null; do
			ip link show dev "$tun" up 2>/dev/null | grep -q . && break
			sleep 1; n=$((n + 1))
		done
		if kill -0 $core 2>/dev/null; then
			rm -f "$RUN/ip6"
			ip -6 addr show dev "$tun" 2>/dev/null | grep -q 'scope global' && touch "$RUN/ip6"
			if locked rules_on; then
				# sing-box opens its listeners just after the TUN is up
				n=0
				while [ $n -lt 15 ] && ! grep -qi ":$DNS_PORT_HEX " /proc/net/udp /proc/net/udp6; do sleep 1; n=$((n + 1)); done
				if [ "$(nvram get singbox_dns)" != 0 ] && [ $n -lt 15 ]; then
					dns_on
					say "运行中，局域网流量和 DNS 都走 $tun"
				else
					dns_off
					say "运行中，局域网流量走 $tun；路由器自己的 DNS 没有接管"
				fi
			else
				say "$tun 没有起来，看系统日志里的 sing-box"
			fi
		fi
		wait $core
		drop_own_rule "$tun"
		if [ $(($(cut -d. -f1 /proc/uptime) - t0)) -lt 60 ]; then fails=$((fails + 1)); else fails=0; fi
		if [ $fails -ge 5 ]; then
			undo; rm -f "$PIDFILE"
			say "sing-box 连续退出 5 次，已停用代理、恢复直连。原因看系统日志里的 sing-box"
			exit 1
		fi
		say "sing-box 退出，5 秒后重启"
		sleep 5
	done
}

start() {
	running && return 0
	rm -f "$PIDFILE"
	start-stop-daemon -S -b -m -p "$PIDFILE" -x /usr/bin/singbox.sh -- supervise
}

stop() {
	local pid n=0
	pid=$(cat "$PIDFILE" 2>/dev/null)
	if [ -n "$pid" ] && kill "$pid" 2>/dev/null; then
		while kill -0 "$pid" 2>/dev/null && [ $n -lt 10 ]; do sleep 1; n=$((n + 1)); done
		kill -9 "$pid" 2>/dev/null
	fi
	killall -q -9 sing-box
	undo
	rm -f "$PIDFILE"
	say "已停止，局域网直连"
}

case "$1" in
	start) start ;;
	stop) if running || [ -f "$DNS_ON" ] || pidof sing-box > /dev/null; then stop; fi ;;
	restart) stop; start ;;
	reload) running && [ -f "$RUN/tun" ] && locked rules_on ;; # the firewall was rebuilt
	supervise) echo $$ > "$PIDFILE"; supervise ;;
	status) cat "$STATE" 2>/dev/null; running ;;
	*) echo "usage: $0 start|stop|restart|reload|status"; exit 1 ;;
esac
