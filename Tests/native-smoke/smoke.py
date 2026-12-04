"""Local generic HTTPS fixture and bounded native-simulator checks; stdlib only."""
import argparse
import http.server
import json
import math
import os
from pathlib import Path
import re
import signal
import ssl
import subprocess
import sys
import threading
import time
import uuid


def run_command(seconds, command):
    process = subprocess.Popen(command, start_new_session=True)
    try:
        return process.wait(timeout=seconds)
    except subprocess.TimeoutExpired:
        print(f"Command exceeded {seconds}s: {command[0]}", file=sys.stderr)
        if os.name == "posix":
            os.killpg(process.pid, signal.SIGTERM)
        else:
            process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            if os.name == "posix":
                os.killpg(process.pid, signal.SIGKILL)
            else:
                process.kill()
            process.wait()
        return 124


def problems(report):
    failures = []
    if not isinstance(report, dict):
        return ["No native metrics received"]
    if "TikiMusicNative/1" not in str(report.get("userAgent", "")):
        failures.append("Metrics did not originate from the native host")
    if report.get("standalone") is not False:
        failures.append("Native host unexpectedly reports PWA standalone mode")
    for group in ["screen", "inner", "visual"]:
        values = report.get(group, {})
        for dimension, expected in [("width", 430), ("height", 932)]:
            actual = values.get(dimension)
            if not isinstance(actual, (int, float)) or not math.isfinite(actual) or abs(actual - expected) > 1:
                failures.append(f"{group}.{dimension}: expected {expected}, received {actual}")
    bottom = report.get("nav", {}).get("bottom")
    if not isinstance(bottom, (int, float)) or abs(bottom - 932) > 1:
        failures.append(f"Navigation does not reach the native viewport bottom: {bottom}")
    if report.get("scrollY") != 0:
        failures.append("The outer document has scrolled")
    for side, minimum in [("top", 44), ("bottom", 20)]:
        inset = report.get("safe", {}).get(side)
        if not isinstance(inset, (int, float)) or not math.isfinite(inset) or inset < minimum:
            failures.append(f"Native {side} safe area has not settled: {inset}")
    return failures


def serve(args):
    output = Path(args.output)
    output.mkdir(parents=True, exist_ok=True)
    run_id = uuid.uuid4().hex
    fixture = Path(__file__).with_name("fixture.html").read_text(encoding="utf-8")
    fixture = fixture.replace("__SMOKE_RUN_ID__", json.dumps(run_id)).encode()
    lock = threading.Lock()
    samples = []

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path not in ["/", "/music"]:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(fixture)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(fixture)

        def do_POST(self):
            size = int(self.headers.get("Content-Length", "0"))
            if self.path != "/metrics" or not 0 < size <= 16384:
                self.send_error(400)
                return
            try:
                report = json.loads(self.rfile.read(size))
                if not isinstance(report, dict) or report.get("runId") != run_id:
                    raise ValueError("Wrong run")
            except (ValueError, UnicodeError):
                self.send_error(400)
                return
            with lock:
                samples.append(report)
                del samples[:-32]
                pending = output / "metrics.json.tmp"
                pending.write_text(json.dumps({"runId": run_id, "samples": samples}, indent=2), encoding="utf-8")
                pending.replace(output / "metrics.json")
            self.send_response(204)
            self.send_header("Content-Length", "0")
            self.end_headers()

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(args.certificate, args.key)
    server.socket = context.wrap_socket(server.socket, server_side=True)
    Path(args.ready).write_text(json.dumps({"port": server.server_port, "runId": run_id}), encoding="utf-8")
    print(f"Generic HTTPS fixture ready on loopback port {server.server_port}", flush=True)
    server.serve_forever()


def wait_ready(args):
    until = time.monotonic() + args.timeout
    while time.monotonic() < until:
        try:
            value = json.loads(Path(args.ready).read_text(encoding="utf-8"))
            print(value["port"], value["runId"])
            return 0
        except (OSError, ValueError, KeyError):
            time.sleep(0.1)
    raise SystemExit("HTTPS fixture failed to become ready")


def wait_metrics(args):
    until = time.monotonic() + args.timeout
    latest = None
    while time.monotonic() < until:
        try:
            value = json.loads((Path(args.output) / "metrics.json").read_text(encoding="utf-8"))
            if value.get("runId") == args.run_id:
                samples = value.get("samples", [])
                latest = samples[-1] if samples else None
                if len(samples) >= 2 and all(not problems(item) for item in samples[-2:]):
                    result = {"passed": True, "nativeIOSSimulator": True, "physicalIPhoneVerified": False, "metrics": latest}
                    (Path(args.output) / "assertions.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
                    print(json.dumps(result, indent=2))
                    return 0
        except (OSError, ValueError):
            pass
        time.sleep(0.25)
    result = {"passed": False, "problems": problems(latest), "metrics": latest}
    (Path(args.output) / "assertions.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    print(json.dumps(result, indent=2), file=sys.stderr)
    return 1


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="mode", required=True)
    run = sub.add_parser("run")
    run.add_argument("seconds", type=int)
    run.add_argument("command", nargs=argparse.REMAINDER)
    sub.add_parser("runtime")
    sub.add_parser("device-type")
    server = sub.add_parser("serve")
    for field in ["certificate", "key", "output", "ready"]:
        server.add_argument(f"--{field}", required=True)
    ready = sub.add_parser("wait-ready")
    ready.add_argument("--ready", required=True)
    ready.add_argument("--timeout", type=int, default=15)
    metrics = sub.add_parser("wait-metrics")
    metrics.add_argument("--output", required=True)
    metrics.add_argument("--run-id", required=True)
    metrics.add_argument("--timeout", type=int, default=45)
    args = parser.parse_args()
    if args.mode == "run":
        return run_command(args.seconds, args.command)
    if args.mode == "serve":
        serve(args)
    elif args.mode == "wait-ready":
        return wait_ready(args)
    elif args.mode == "wait-metrics":
        return wait_metrics(args)
    elif args.mode == "runtime":
        candidates = [item for item in json.load(sys.stdin)["runtimes"] if item.get("isAvailable") and ".iOS-" in item["identifier"]]
        if not candidates:
            raise SystemExit("No installed iOS Simulator runtime; this smoke never downloads runtimes")
        candidates.sort(key=lambda item: tuple(map(int, re.findall(r"\d+", item["version"]))), reverse=True)
        print(candidates[0]["identifier"])
    elif args.mode == "device-type":
        candidates = [item for item in json.load(sys.stdin)["devicetypes"] if item["name"] == "iPhone 16 Plus"]
        if not candidates:
            raise SystemExit("Installed Xcode has no iPhone 16 Plus device type")
        print(candidates[0]["identifier"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
