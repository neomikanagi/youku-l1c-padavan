// probe: short network checks for the LAN client in the test.
//
//	probe http|udp <address>             connect, print what came back
//	probe many <address> <n>             n connections open at the same time, then one request on each
//	probe dns <server> <name>            look a name up
//	probe page <url> <text>...           fetch a page of the router's web interface, look for the texts
//	probe apply <url> <file> <k=v>...    press "Apply" on the sing-box page with this config.json
package main

import (
	"context"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const wait = 8 * time.Second

func fail(err error) {
	if err != nil {
		fmt.Println("FAIL", err)
		os.Exit(1)
	}
}

func web(method, to string, form url.Values) (int, string) {
	req, err := http.NewRequest(method, to, strings.NewReader(form.Encode()))
	fail(err)
	if form != nil {
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	}
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")
	req.Header.Set("Connection", "close")
	if os.Getenv("NOAUTH") == "" {
		req.SetBasicAuth("admin", "admin")
	}
	res, err := (&http.Client{Timeout: 60 * time.Second}).Do(req)
	fail(err)
	body, err := io.ReadAll(res.Body)
	fail(err)
	return res.StatusCode, string(body)
}

func main() {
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
		start, n, total, last := time.Now(), 0, 0, ""
		for {
			n, err = c.Read(buf)
			if n > 0 {
				total += n
				last = string(buf[:n])
				c.SetDeadline(time.Now().Add(wait))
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
		fmt.Println("OK", total, "bytes in", time.Since(start).Round(time.Millisecond), "ended with", err, last)
	case "many":
		n := 0
		fmt.Sscan(os.Args[3], &n)
		var opened, answered sync.WaitGroup
		var good atomic.Int32
		start := time.Now()
		for range n {
			opened.Add(1)
			answered.Add(1)
			go func() {
				defer answered.Done()
				c, err := net.DialTimeout("tcp", addr, 60*time.Second)
				opened.Done()
				if err != nil {
					return
				}
				defer c.Close()
				opened.Wait()
				c.SetDeadline(time.Now().Add(120 * time.Second))
				c.Write([]byte("GET / HTTP/1.0\r\n\r\n"))
				if b, _ := io.ReadAll(c); strings.HasSuffix(string(b), "path=proxy") {
					good.Add(1)
				}
			}()
		}
		answered.Wait()
		fmt.Printf("answered=%d of %d in %s\n", good.Load(), n, time.Since(start).Round(time.Second))
	case "dns":
		r := net.Resolver{PreferGo: true, Dial: func(ctx context.Context, _, _ string) (net.Conn, error) {
			return (&net.Dialer{Timeout: wait}).DialContext(ctx, "udp", addr)
		}}
		ctx, cancel := context.WithTimeout(context.Background(), wait)
		defer cancel()
		ips, err := r.LookupIP(ctx, "ip4", os.Args[3])
		fail(err)
		fmt.Println("OK", ips[0])
	case "page":
		code, body := web("GET", addr, nil)
		missing := []string{}
		for _, t := range os.Args[3:] {
			if !strings.Contains(body, t) {
				missing = append(missing, t)
			}
		}
		fmt.Println("status", code, "bytes", len(body), "missing", missing)
	case "apply":
		cfg, err := os.ReadFile(os.Args[3])
		fail(err)
		form := url.Values{
			"current_page":        {"/Advanced_Services_SingBox.asp"},
			"next_page":           {""},
			"sid_list":            {"LANHostConfig;General;Storage;"},
			"action_mode":         {" Apply "},
			"singbox.config.json": {strings.ReplaceAll(string(cfg), "\n", "\r\n")}, // as browsers send it
		}
		for _, kv := range os.Args[4:] {
			k, v, _ := strings.Cut(kv, "=")
			form.Set(k, v)
		}
		code, _ := web("POST", addr, form)
		fmt.Println("status", code)
	}
}
