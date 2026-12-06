#!/usr/bin/env python3
"""Loopback backend for local use or an HTTPS reverse-proxied shared service."""

from __future__ import annotations

import argparse
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, unquote, urlsplit
from local_service import LocalService
from local_service_common import API_PREFIX, MAX_BODY, ServiceError

class LocalServiceServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, address: tuple[str, int], service: LocalService):
        super().__init__(address, RequestHandler)
        self.service = service

class RequestHandler(BaseHTTPRequestHandler):
    server: LocalServiceServer
    protocol_version = "HTTP/1.1"

    def log_message(self, _format: str, *args: Any) -> None:
        if os.environ.get("BATTLEMONSTER_SERVICE_LOG"):
            super().log_message(_format, *args)

    def _send(self, status: int, payload: dict[str, Any]) -> None:
        encoded = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(encoded)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self._cors_headers()
        self.end_headers()
        self.wfile.write(encoded)

    def _cors_headers(self) -> None:
        # Web 导出的页面与本地服务不同源（游戏在 80xx，服务在 8765）：预检与
        # 实际请求都要求这些响应头，否则 Web 版永远连不上本地服务。
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers",
                         "Content-Type, Authorization, Idempotency-Key, X-Service-Id")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
        self.send_header("Access-Control-Max-Age", "600")

    def do_OPTIONS(self) -> None:
        self.send_response(204)
        self._cors_headers()
        self.send_header("Content-Length", "0")
        self.end_headers()

    def _handle(self) -> None:
        try:
            parsed = urlsplit(self.path)
            if parsed.path != "/api/v1/health" and not parsed.path.startswith(API_PREFIX + "/"):
                raise ServiceError(404, "not_found", "Route not found.")
            if parsed.path.startswith(API_PREFIX + "/") and ".." in parsed.path:
                raise ServiceError(400, "invalid_path", "Invalid API path.")
            body: Any = {}
            if self.command in ["POST", "PUT", "PATCH"]:
                length_text = self.headers.get("Content-Length", "")
                if not length_text.isdigit():
                    raise ServiceError(411, "length_required", "Content-Length is required.")
                length = int(length_text)
                if length > MAX_BODY:
                    raise ServiceError(413, "body_too_large", "Request body exceeds 1 MB.")
                raw = self.rfile.read(length)
                try:
                    body = json.loads(raw.decode("utf-8")) if raw else {}
                except (UnicodeError, json.JSONDecodeError) as error:
                    raise ServiceError(400, "invalid_json", "Request body must be valid UTF-8 JSON.") from error
            auth = self.headers.get("Authorization", "")
            token = auth[7:] if auth.startswith("Bearer ") else None
            status, response = self.server.service.request(
                self.command, parsed.path, body, token, parsed.query,
                self.headers.get("Idempotency-Key"), self.headers.get("X-Service-Id"))
            self._send(status, response)
        except ServiceError as error:
            self._send(error.status, {"error": error.code, "message": str(error)})
        except (BrokenPipeError, ConnectionResetError):
            return
        except Exception as error:
            self._send(500, {"error": "internal_error", "message": "Local service request failed."})
            if os.environ.get("BATTLEMONSTER_SERVICE_LOG"):
                raise error

    do_GET = _handle
    do_POST = _handle
    do_PUT = _handle
    do_DELETE = _handle

def main() -> None:
    default_data_dir = Path(os.environ.get("LOCALAPPDATA", Path.home() / ".local" / "share")) \
        / "BattleMonster" / "local-service"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1",
                        help="must be a loopback address (default: 127.0.0.1)")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--data-dir", type=Path, default=default_data_dir)
    parser.add_argument("--shared", action="store_true",
                        help="disable local-only simulation writes for an HTTPS-proxied shared service")
    args = parser.parse_args()
    if args.host not in ["127.0.0.1", "::1", "localhost"]:
        parser.error("this service is loopback-only; use 127.0.0.1 or ::1")
    if not 0 <= args.port <= 65535:
        parser.error("port must be in range 0-65535")
    service = LocalService(args.data_dir, shared=args.shared)
    server = LocalServiceServer((args.host, args.port), service)
    print(f"BattleMonster local service listening at http://{args.host}:{server.server_port}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()

if __name__ == "__main__":
    main()
