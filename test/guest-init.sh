#!/bin/sh
# PID 1 in the emulated router: the firmware's real root filesystem, kernel version,
# busybox, iptables, dnsmasq, singbox.sh and sing-box. Only what needs the router's
# chips is replaced: nvram, and rc's part in restarting dnsmasq.
export PATH=/sbin:/usr/sbin:/bin:/usr/bin
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t tmpfs tmpfs /tmp
mount -t devtmpfs devtmpfs /dev 2>/dev/null
mkdir -p /tmp/etc /tmp/var/run /tmp/var/log /dev/net
cp -a /etc/. /tmp/etc/ 2>/dev/null
mount --bind /tmp/etc /etc 2>/dev/null
mount --bind /tmp/var /var 2>/dev/null
[ -c /dev/net/tun ] || mknod /dev/net/tun c 10 200
mkdir -p /etc/storage/singbox /var/run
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
	sync; reboot -f 2>/dev/null; echo b > /proc/sysrq-trigger; sleep 100
}

# --- stand-ins
NV=/tmp/nv; mkdir -p $NV
cat > /tmp/nvram <<'X'
#!/bin/sh
case "$1" in get) cat "/tmp/nv/$2" 2>/dev/null; echo ;; set) echo "${2#*=}" > "/tmp/nv/${2%%=*}" ;; esac
X
cat > /tmp/restart_dhcpd <<'X'
#!/bin/sh
# As rc/services_ex.c does it
killall -q dnsmasq; sleep 1
{ echo "interface=br0"; echo "bind-dynamic"; echo "user=nobody"; echo "no-negcache"
  if [ -f /var/run/singbox.dns ]; then echo "server=127.0.0.1#5335"; echo no-resolv
  else echo "server=10.0.2.2#5300"; echo no-resolv; fi; } > /etc/dnsmasq.conf
dnsmasq
X
chmod +x /tmp/nvram /tmp/restart_dhcpd
mount --bind /tmp/nvram "$(which nvram)" && mount --bind /tmp/restart_dhcpd /sbin/restart_dhcpd || bad "stand-ins"
for kv in singbox_enable=1 singbox_dns=1 singbox_lan_mode=0 singbox_lan_list=; do nvram set $kv; done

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
iptables -P INPUT DROP; iptables -P FORWARD DROP
ip6tables -P INPUT DROP; ip6tables -P FORWARD DROP
base_rules() {
	local c
	for c in iptables ip6tables; do
		$c -F; $c -t mangle -F PREROUTING
		$c -A INPUT -m conntrack --ctstate INVALID -j DROP
		$c -A INPUT -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
		$c -A INPUT -i lo -j ACCEPT; $c -A INPUT -i br0 -j ACCEPT
		$c -A FORWARD -m conntrack --ctstate INVALID -j DROP
		$c -A FORWARD -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
		$c -A FORWARD -i br0 -j ACCEPT
	done
	ip6tables -A INPUT -p icmpv6 -j ACCEPT
	iptables -t nat -F; iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE
}
base_rules
restart_dhcpd
sleep 3

echo "kernel $(uname -r), $(grep MemTotal /proc/meminfo)"
expect "direct before start" "path=direct" client http 198.51.100.7:80
expect "dns before start" "198.51.100.1" client dns 192.168.2.1:53 where.test

# --- a config that was never filled in must leave the network alone
cp /usr/share/storage/singbox/config.json /etc/storage/singbox/config.json
singbox.sh start; sleep 4
expect "unfilled config is refused" "server.example.com" cat /tmp/sbstate.txt
expect "and changes nothing" "path=direct" client http 198.51.100.7:80
singbox.sh stop

run_with() { # name config
	local n=0
	cp "$2" /etc/storage/singbox/config.json
	singbox.sh restart
	while [ $n -lt 150 ] && ! grep -q '运行中' /tmp/sbstate.txt; do sleep 1; n=$((n + 1)); done
	echo "$1: up after ${n}s: $(cat /tmp/sbstate.txt)"
}

for proto in reality hysteria2; do
	run_with $proto /test/$proto.json
	expect "$proto tcp goes through the proxy" "path=proxy" client http 198.51.100.7:80
	expect "$proto udp goes through the proxy" "path=proxy" client udp 198.51.100.7:9999
	expect "$proto ipv6 goes through the proxy" "path=proxy" client http '[2001:db8::7]:80'
	expect "$proto dns through dnsmasq" "198.51.100.2" client dns 192.168.2.1:53 where.test
	expect "$proto dns to an outside server is caught" "198.51.100.2" client dns 198.51.100.53:53 where.test
	expect "$proto 8 MB download" "path=proxy" client http 198.51.100.7:81
	echo "$proto memory: $(grep -E 'VmRSS|VmHWM' /proc/$(pidof sing-box)/status | tr -s '\t ' ' ' | tr '\n' ' ') $(grep MemFree /proc/meminfo)"
done
expect "LAN and private addresses stay direct" "path=private" client http 10.0.2.2:8080

base_rules; singbox.sh reload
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
base_rules; singbox.sh reload
expect "nor when the firewall is rebuilt meanwhile" "FAIL" client http 198.51.100.7:80
n=0; while [ $n -lt 90 ]; do sleep 2; n=$((n + 2)); grep -q '运行中' /tmp/sbstate.txt && break; done
expect "comes back by itself (${n}s)" "path=proxy" client http 198.51.100.7:80

singbox.sh stop
expect "direct after stop" "path=direct" client http 198.51.100.7:80
expect "dns after stop" "198.51.100.1" client dns 192.168.2.1:53 where.test
expect "no rules left" "left=0" sh -c 'echo left=$( (iptables-save; ip6tables-save; ip rule; ip -6 rule; ip route show table 233) 2>/dev/null | grep -ciE "singbox|singtun|lookup 233|unreachable default")'
finish
