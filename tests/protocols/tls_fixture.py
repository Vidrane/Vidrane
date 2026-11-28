"""HTTPS fixture with a deliberately untrusted self-signed certificate."""
import http.server
import pathlib
import ssl
import sys

base = pathlib.Path(sys.argv[1])

class DAV(http.server.BaseHTTPRequestHandler):
    def do_PROPFIND(self):
        body = b'<multistatus xmlns="DAV:"/>'
        self.send_response(207)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), DAV)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(base / "cert.pem", base / "key.pem")
server.socket = ctx.wrap_socket(server.socket, server_side=True)
(base / "tls-port").write_text(str(server.server_port), encoding="ascii")
server.serve_forever()
