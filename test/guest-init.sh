#!/bin/sh
# PID 1 in the emulated router: the firmware's real root filesystem, kernel version,
# nvram driver, web server, rc (firewall, dnsmasq, service control), singbox.sh and
# sing-box. Missing are the switch, the Wi-Fi and the flash.
export PATH=/sbin:/usr/sbin:/bin:/usr/bin
dev_init.sh # the firmware's own: /dev, /etc, /var, default files
mknod /dev/nvram c 228 0 # rc/init.c, init_nodes()
[ -c /dev/net/tun ] && echo "kernel made /dev/net/tun"
echo "admin:x:0:0:root:/:/bin/sh
nobody:x:99:99:nobody:/:/bin/false" > /etc/passwd
printf 'root:x:0:\nnobody:x:99:\n' > /etc/group
syslogd -O /tmp/syslog 2>/dev/null

FAILED=0
ok()   { echo "PASS $1"; }
bad()  { echo "FAIL $1"; FAILED=1; }
expect() { # name pattern command...
	local name="$1" pat="$2" out; shift 2
	out=$("$@" 2>&1)
	case "$out" in *$pat*) ok "$name" ;; *) bad "$name: wanted '$pat', got '$out'" ;; esac
}
client() { ip netns exec client /test/probe "$@"; }
finish() {
	[ $FAILED = 0 ] || { echo "--- state"; cat /tmp/sbstate.txt; echo "--- log"; tail -n 40 /tmp/syslog; iptables-save | grep -i sing; ip rule; ip route show table 233; }
	echo "RESULT failed=$FAILED"
	sleep 1
	exit 0 # the kernel gives up without its first process, and QEMU ends
}

# --- settings: the router's own driver and factory defaults, then what this network needs
sh /test/defaults || bad "factory settings"
nvram set sw_mode=1 set wan_route_x=IP_Routed set http_username=admin set http_passwd=admin set http_access=0 \
	set lan_ipaddr=192.168.2.1 set lan_netmask=255.255.255.0 set dhcp_enable_x=0 set ip6_service=static6 \
	set wan_proto=static set wan0_proto=static set wan0_ifname=eth0 set wan0_ifname_t=eth0 set wan0_ipaddr=10.0.2.15 set wan0_dns=10.0.2.2
expect "nvram works" "0/1" sh -c 'echo $(nvram get singbox_enable)/$(nvram get singbox_dns)'
[ $FAILED = 0 ] || finish
echo "nameserver 10.0.2.2" > /etc/resolv.conf

# --- the network: eth0 is the WAN, br0 the LAN, one client in its own namespace
echo 1 > /proc/sys/net/ipv4/ip_forward
echo 1 > /proc/sys/net/ipv6/conf/all/forwarding
echo 0 > /proc/sys/net/ipv4/conf/all/rp_filter; echo 2 > /proc/sys/net/ipv4/conf/default/rp_filter # rc/init.c
ip link set lo up
ip addr add 10.0.2.15/24 dev eth0; ip link set eth0 up; ip route add default via 10.0.2.2
brctl addbr br0; ip addr add 192.168.2.1/24 dev br0; ip -6 addr add fd00:2::1/64 dev br0 2>/dev/null; ip link set br0 up
mkdir -p /var/run/netns
ip netns add client
ip link add veth0 type veth peer name veth1
brctl addif br0 veth0; ip link set veth0 up
ip link set veth1 netns client
ip netns exec client sh -c 'ip link set lo up; ip addr add 192.168.2.10/24 dev veth1; ip link set veth1 up; ip route add default via 192.168.2.1; ip -6 addr add fd00:2::10/64 dev veth1; ip -6 route add default via fd00:2::1'
restart_firewall
expect "the firmware's firewall is up" "-P FORWARD DROP" iptables -S FORWARD
expect "and its NAT" "eth0" iptables -t nat -S POSTROUTING
restart_dhcpd
httpd -p 80
sleep 3

echo "kernel $(uname -r), $(grep MemTotal /proc/meminfo)"
expect "direct before start" "path=direct" client http 198.51.100.7:80
expect "dns before start" "198.51.100.1" client dns 192.168.2.1:53 where.test

[ $FAILED = 0 ] || finish

# --- the web page
PAGE=http://192.168.2.1/Advanced_Services_SingBox.asp
apply() { # config key=value...
	expect "the web page takes $(basename $1)" "status 200" client apply http://192.168.2.1/start_apply.htm "$@"
	# init's part: httpd leaves a marker for each service it wants restarted
	local n=0
	while [ $n -lt 10 ] && [ ! -f /tmp/rc_notification/restart_singbox ]; do sleep 1; n=$((n + 1)); done
	if rm /tmp/rc_notification/restart_singbox 2>/dev/null; then ok "and asks for a restart"; else bad "no restart asked: $(ls /tmp/rc_notification)"; fi
	restart_singbox
}
expect "the web page wants a password" "status 401" env NOAUTH=1 ip netns exec client /test/probe page $PAGE
expect "the web page is there, in Chinese" "status 200" client page $PAGE '哪些设备走代理' 'server.example.com' '</html>'
expect "and complete" "missing []" client page $PAGE '哪些设备走代理' 'server.example.com' '</html>'
expect "the menu lists it" "missing []" client page http://192.168.2.1/state.js 'Advanced_Services_SingBox.asp' 'found_app_singbox'

# --- a config that was never filled in must leave the network alone
nvram set singbox_enable=1
restart_singbox; sleep 4
expect "unfilled config is refused" "server.example.com" cat /tmp/sbstate.txt
expect "and changes nothing" "path=direct" client http 198.51.100.7:80

run_with() { # name config
	local n=0
	apply "$2" singbox_enable=1 singbox_dns=1 singbox_lan_mode=0 singbox_lan_list=
	expect "the config is saved as typed" "same" sh -c "[ \"\$(md5sum < $2)\" = \"\$(md5sum < /etc/storage/singbox/config.json)\" ] && echo same"
	while [ $n -lt 150 ] && ! grep -q '运行中' /tmp/sbstate.txt; do sleep 1; n=$((n + 1)); done
	echo "$1: up after ${n}s: $(cat /tmp/sbstate.txt)"
	expect "the web page shows it running" "missing []" client page $PAGE '运行中'
}

for proto in reality hysteria2; do
	run_with $proto /test/$proto.json
	expect "$proto tcp goes through the proxy" "path=proxy" client http 198.51.100.7:80
	expect "$proto udp goes through the proxy" "path=proxy" client udp 198.51.100.7:9999
	expect "$proto ipv6 goes through the proxy" "path=proxy" client http '[2001:db8::7]:80'
	expect "$proto dns through dnsmasq" "198.51.100.2" client dns 192.168.2.1:53 where.test
	expect "$proto dns to an outside server is caught" "198.51.100.2" client dns 198.51.100.53:53 where.test
	expect "$proto 8 MB download" "path=proxy" client http 198.51.100.7:81
	echo "$proto: $(client http 198.51.100.7:81)"
	# Reality needs a handshake for each connection, which this CPU does about eight times a second.
	many=150; [ $proto = reality ] && many=30
	expect "$proto $many connections at once" "answered=$many of $many" client many 198.51.100.7:80 $many
	echo "$proto memory: $(grep -E 'VmRSS|VmHWM' /proc/$(pidof sing-box)/status | tr -s '\t ' ' ' | tr '\n' ' ') $(grep MemFree /proc/meminfo)"
done
expect "LAN and private addresses stay direct" "path=private" client http 10.0.2.2:8080

# wgc.sh, the firmware's WireGuard client, puts this behind singbox.sh's chain
iptables -t mangle -A PREROUTING -s 192.168.2.0/24 -j CONNMARK --restore-mark
expect "tcp stays proxied next to the WireGuard client" "path=proxy" client http 198.51.100.7:80
expect "and udp" "path=proxy" client udp 198.51.100.7:9999
expect "and private addresses direct" "path=private" client http 10.0.2.2:8080
iptables -t mangle -D PREROUTING -s 192.168.2.0/24 -j CONNMARK --restore-mark

restart_firewall
expect "survives a firewall rebuild" "path=proxy" client http 198.51.100.7:80

for t in "1 192.168.2.10 proxy" "1 192.168.2.99 direct" "2 192.168.2.10 direct" "2 192.168.2.99 proxy"; do
	set -- $t
	nvram set singbox_lan_mode=$1; nvram set singbox_lan_list=$2; singbox.sh reload
	expect "device list mode $1 with $2" "path=$3" client http 198.51.100.7:80
done
mac=$(ip netns exec client cat /sys/class/net/veth1/address 2>/dev/null); [ -n "$mac" ] || mac=$(ip netns exec client ip link show veth1 | sed -n 's/.*ether \([0-9a-f:]*\).*/\1/p')
nvram set singbox_lan_mode=2; nvram set singbox_lan_list=$mac; singbox.sh reload
expect "device list by MAC $mac" "path=direct" client http 198.51.100.7:80
nvram set singbox_lan_mode=0; nvram set singbox_lan_list=; singbox.sh reload

kill -9 $(pidof sing-box); sleep 2
expect "nothing leaks while sing-box is down" "FAIL" client http 198.51.100.7:80
restart_firewall
expect "nor when the firewall is rebuilt meanwhile" "FAIL" client http 198.51.100.7:80
n=0; while [ $n -lt 90 ]; do sleep 2; n=$((n + 2)); grep -q '运行中' /tmp/sbstate.txt && break; done
expect "comes back by itself (${n}s)" "path=proxy" client http 198.51.100.7:80

apply /test/hysteria2.json singbox_enable=0
expect "switched off" "0" nvram get singbox_enable
expect "direct after stop" "path=direct" client http 198.51.100.7:80
expect "dns after stop" "198.51.100.1" client dns 192.168.2.1:53 where.test
expect "no rules left" "left:." sh -c 'echo "left:$( (iptables-save; ip6tables-save; ip rule; ip -6 rule; ip route show table 233; ip -6 route show table 233) 2>/dev/null | grep -iE "singbox|singtun|lookup 233|unreachable default")."'
finish
