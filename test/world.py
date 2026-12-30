"""The outside world for the emulated router. Each service answers with the path a
connection took: 198.51.100.7 is reached directly, .8 only through the proxy server,
which sends connections for .7 there."""
import socket, socketserver, ssl, struct, sys, threading


def tcp(addr, port, text, size=0, v6=False):
    class H(socketserver.BaseRequestHandler):
        def handle(self):
            self.request.recv(2048)
            self.request.sendall(b"HTTP/1.0 200 OK\r\n\r\n" + b"x" * size + text)

    class S(socketserver.ThreadingTCPServer):
        allow_reuse_address = True
        daemon_threads = True
        address_family = socket.AF_INET6 if v6 else socket.AF_INET

    threading.Thread(target=S((addr, port), H).serve_forever, daemon=True).start()


def udp(addr, port, answer):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((addr, port))

    def loop():
        while True:
            data, peer = s.recvfrom(2048)
            out = answer(data)
            if out:
                s.sendto(out, peer)

    threading.Thread(target=loop, daemon=True).start()


def dns(ip):
    def answer(q):
        end = q.index(b"\0", 12) + 5
        qtype = struct.unpack(">H", q[end - 4:end - 2])[0]
        head = q[:2] + b"\x81\x80\0\1" + (b"\0\1" if qtype == 1 else b"\0\0") + b"\0\0\0\0"
        rr = b"\xc0\x0c\0\1\0\1\0\0\0\x3c\0\4" + socket.inet_aton(ip) if qtype == 1 else b""
        return head + q[12:end] + rr
    return answer


def tls13(port, cert, key):  # what the Reality server pretends to be
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_3
    ctx.load_cert_chain(cert, key)
    ctx.set_alpn_protocols(["h2", "http/1.1"])
    ls = socket.create_server(("127.0.0.1", port), reuse_port=True)

    def one(c):
        try:
            with ctx.wrap_socket(c, server_side=True) as t:
                t.recv(1024)
        except OSError:
            pass

    def loop():
        while True:
            threading.Thread(target=one, args=(ls.accept()[0],), daemon=True).start()

    threading.Thread(target=loop, daemon=True).start()


tcp("198.51.100.7", 80, b"path=direct")
tcp("198.51.100.8", 80, b"path=proxy")
tcp("198.51.100.7", 81, b"path=direct", 8 << 20)
tcp("198.51.100.8", 81, b"path=proxy", 8 << 20)
tcp("2001:db8::7", 80, b"path=direct", v6=True)
tcp("2001:db8::8", 80, b"path=proxy", v6=True)
tcp("0.0.0.0", 8080, b"path=private")
udp("198.51.100.7", 9999, lambda d: b"path=direct")
udp("198.51.100.8", 9999, lambda d: b"path=proxy")
udp("127.0.0.1", 53, dns("198.51.100.1"))  # QEMU shows it as 10.0.2.2, the provider's DNS
udp("127.0.0.1", 5301, dns("198.51.100.2"))
tls13(9443, sys.argv[1], sys.argv[2])
print("world is up", flush=True)
threading.Event().wait()
