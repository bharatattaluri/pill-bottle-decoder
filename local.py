"""Run Pill Bottle Decoder locally: serves the page and the API on one port.

Usage: AWS_PROFILE=<profile> AWS_REGION=us-west-2 python3 local.py   (then open http://localhost:8080)
"""
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "lambda"))
import handler  # noqa: E402

PAGE = open(os.path.join(os.path.dirname(__file__), "web", "index.html")).read().replace("__API_URL__", "/api")
PORT = int(os.environ.get("PORT", "8080"))


class App(BaseHTTPRequestHandler):
    def _send(self, status, body, ctype):
        data = body.encode()
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self._send(200, PAGE, "text/html; charset=utf-8")

    def do_POST(self):
        if self.path != "/api":
            return self._send(404, "{}", "application/json")
        body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        try:
            out = handler.handler({"body": body}, None)
        except Exception as e:  # surface Bedrock/credential errors to the page
            out = {"statusCode": 500, "body": json.dumps({"error": f"{type(e).__name__}: {e}"})}
        self._send(out["statusCode"], out["body"], "application/json")


if __name__ == "__main__":
    print(f"Pill Bottle Decoder running at http://localhost:{PORT}")
    ThreadingHTTPServer(("127.0.0.1", PORT), App).serve_forever()
