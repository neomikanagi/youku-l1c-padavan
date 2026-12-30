// probe http|udp|dns <address> [name]: one short network check, for the LAN client in the test.
package main

import (
	"context"
	"fmt"
	"net"
	"os"
	"time"
)

func fail(err error) {
	if err != nil {
		fmt.Println("FAIL", err)
		os.Exit(1)
	}
}

func main() {
	const wait = 8 * time.Second
	kind, addr := os.Args[1], os.Args[2]
	buf := make([]byte, 2048)
	switch kind {
	case "http", "udp":
		network := map[string]string{"http": "tcp", "udp": "udp"}[kind]
		c, err := net.DialTimeout(network, addr, wait)
		fail(err)
		c.SetDeadline(time.Now().Add(wait))
		_, err = c.Write([]byte("GET / HTTP/1.0\r\n\r\n"))
		fail(err)
		n, total, last := 0, 0, ""
		for {
			n, err = c.Read(buf)
			if n > 0 {
				total += n
				last = string(buf[:n])
			}
			if err != nil || kind == "udp" {
				break
			}
		}
		if total == 0 {
			fail(fmt.Errorf("no answer: %v", err))
		}
		if len(last) > 40 {
			last = last[len(last)-40:]
		}
		fmt.Println("OK", total, last)
	case "dns":
		r := net.Resolver{PreferGo: true, Dial: func(ctx context.Context, _, _ string) (net.Conn, error) {
			return (&net.Dialer{Timeout: wait}).DialContext(ctx, "udp", addr)
		}}
		ctx, cancel := context.WithTimeout(context.Background(), wait)
		defer cancel()
		ips, err := r.LookupIP(ctx, "ip4", os.Args[3])
		fail(err)
		fmt.Println("OK", ips[0])
	}
}
