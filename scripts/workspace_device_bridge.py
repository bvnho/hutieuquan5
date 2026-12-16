"""Local bridge for an authorised Odoo client, serial devices and the OS print queue."""

import argparse
import json
import os
import subprocess
import sys
import time
from urllib.parse import urlsplit

import requests


class Gateway:
    def __init__(self):
        self.url = os.environ["HUTIEU_ODOO_URL"].rstrip("/")
        parsed = urlsplit(self.url)
        if (not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment
                or parsed.scheme not in ("http", "https")
                or (parsed.scheme == "http" and parsed.hostname not in ("127.0.0.1", "localhost", "::1"))):
            raise ValueError("Dùng địa chỉ HTTPS hoặc HTTP trên máy đang chạy cầu nối.")
        self.session = requests.Session()
        self.session.headers.update({
            "Authorization": "bearer " + os.environ["HUTIEU_GATEWAY_KEY"],
            "X-Odoo-Database": os.environ.get("HUTIEU_ODOO_DB", "hutieu"),
        })

    def request(self, model, method, values):
        response = self.session.post(f"{self.url}/json/2/{model}/{method}", json=values, timeout=12,
                                     allow_redirects=False)
        if response.status_code != 200:
            raise RuntimeError(f"Odoo trả mã HTTP {response.status_code}.")
        return response.json()


def send_to_printer(queue, content):
    if not queue or queue.startswith("-"):
        raise ValueError("Tên máy in không hợp lệ.")
    if sys.platform == "win32":
        import win32print
        printer = win32print.OpenPrinter(queue)
        try:
            win32print.StartDocPrinter(printer, 1, ("Van ban quan Hutieu", None, "RAW"))
            try:
                win32print.WritePrinter(printer, content)
            finally:
                win32print.EndDocPrinter(printer)
        finally:
            win32print.ClosePrinter(printer)
    else:
        subprocess.run(["lp", "-d", queue], input=content, check=True, timeout=30)


def printer_loop(gateway, code, queue):
    while True:
        job = gateway.request("hutieu.iot.device", "bridge_claim_print", {"code": code})
        if job:
            try:
                send_to_printer(queue, (job["text"] + "\n").encode("utf-8"))
                ok = True
            except (OSError, subprocess.SubprocessError, ImportError, ValueError):
                print("Không chuyển được văn bản vào hàng đợi máy in.", file=sys.stderr)
                ok = False
            gateway.request("hutieu.iot.device", "bridge_finish_print", {"code": code, "key": job["key"], "ok": ok})
        time.sleep(3)


def forward_readings(gateway, stream, code):
    # Feed value lines only. Device-specific framing and units can be handled at the input.
    for line in stream:
        value = line.strip()
        if value:
            result = gateway.request("hutieu.iot.device", "bridge_reading", {"code": code, "value": value})
            print(json.dumps(result, ensure_ascii=False), flush=True)


def serial_lines(port):
    while True:
        line = port.read_until(size=256)
        if line.endswith(b"\n"):
            yield line.decode("utf-8")


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest="mode", required=True)
    reading = commands.add_parser("reading")
    reading.add_argument("code")
    reading.add_argument("--port", help="Cổng serial. Bỏ trống để đọc từ stdin.")
    reading.add_argument("--baud", type=int, default=9600)
    printer = commands.add_parser("printer")
    printer.add_argument("code")
    printer.add_argument("queue")
    phone = commands.add_parser("phone")
    for arg in ("call_key", "number", "direction", "event"):
        phone.add_argument(arg)
    args = parser.parse_args()
    gateway = Gateway()
    if args.mode == "printer":
        printer_loop(gateway, args.code, args.queue)
    elif args.mode == "phone":
        print(gateway.request("hutieu.phone.log", "bridge_call",
                              {name: getattr(args, name) for name in ("call_key", "number", "direction", "event")}))
    elif args.port:
        import serial
        with serial.Serial(args.port, args.baud, timeout=1) as port:
            forward_readings(gateway, serial_lines(port), args.code)
    else:
        forward_readings(gateway, sys.stdin, args.code)


if __name__ == "__main__":
    main()
