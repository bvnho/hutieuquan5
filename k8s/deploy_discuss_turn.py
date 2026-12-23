"""Deploy the private Discuss relay and register it in the Odoo database."""
import argparse
import base64
import json
from pathlib import Path
import secrets
import socket
import subprocess
from urllib.parse import urlsplit


NAME = "hutieu-discuss-turn"


def kubectl(base, *args, stdin=None):
    result = subprocess.run(
        [*base, *args], input=stdin, text=True, encoding="utf-8",
        capture_output=True, check=False,
    )
    if result.returncode:
        # Do not include an API response or submitted credentials in output.
        raise SystemExit(f"kubectl {' '.join(args[:3])} failed ({result.returncode}).")
    return result.stdout


def credentials(base):
    stored = kubectl(base, "get", "secret", NAME, "--ignore-not-found", "-o", "json")
    if stored:
        data = json.loads(stored)["data"]
        return tuple(base64.b64decode(data[key]).decode() for key in ("username", "credential"))

    user, password = NAME, secrets.token_urlsafe(32)
    secret = {
        "apiVersion": "v1",
        "kind": "Secret",
        "metadata": {"name": NAME},
        "type": "Opaque",
        "stringData": {"username": user, "credential": password},
    }
    kubectl(base, "create", "-f", "-", stdin=json.dumps(secret))
    return user, password


def relay_endpoint(base, preferred_host, public_port=None):
    service = json.loads(kubectl(base, "get", "service", NAME, "-o", "json"))
    if public_port:
        # Service ClusterIP: điện thoại vào qua cổng TCP công khai do hạ tầng trỏ vào service.
        try:
            with socket.create_connection((preferred_host, public_port), timeout=5):
                pass
        except OSError:
            print(f"Cảnh báo: chưa nối được {preferred_host}:{public_port} từ máy này. Vẫn đăng ký cho Odoo.")
        return preferred_host, public_port
    if "nodePort" not in service["spec"]["ports"][0]:
        raise SystemExit("Service là ClusterIP: truyền --public-host và --public-port (cổng công khai hạ tầng đã trỏ).")
    port = service["spec"]["ports"][0]["nodePort"]
    if preferred_host:
        hosts = [preferred_host]
    else:
        api_url = kubectl(
            base, "config", "view", "--minify", "-o",
            "jsonpath={.clusters[0].cluster.server}",
        )
        pods = json.loads(kubectl(base, "get", "pods", "-l", "app=hutieu", "-o", "json"))
        hosts = [
            urlsplit(api_url).hostname,
            *(pod.get("status", {}).get("hostIP") for pod in pods["items"]),
        ]

    for host in dict.fromkeys(filter(None, hosts)):
        try:
            with socket.create_connection((host, port), timeout=3):
                return host, port
        except OSError:
            continue
    raise SystemExit("The TURN NodePort is not reachable from this machine. Odoo ICE settings were left untouched.")


def register_odoo(base, database, host, port, user, password):
    if ":" in host:
        host = f"[{host}]"
    values = dict(
        server_type="turn", uri=f"{host}:{port}?transport=tcp",
        username=user, credential=password,
    )
    script = f"""
model = env["mail.ice.server"]
entry = model.search([("username", "=", {user!r})])
values = {values!r}
if entry:
    entry.write(values)
else:
    model.create(values)
env.cr.commit()
print("DISCUSS_TURN_CONFIGURED")
"""
    output = kubectl(
        base, "exec", "-i", "deploy/hutieu-odoo", "-c", "odoo", "--",
        "bash", "-ec",
        'exec odoo shell -d "$1" --no-http --db_host "$HOST" --db_user "$USER" --db_password "$PASSWORD"',
        "odoo", database, stdin=script,
    )
    if "DISCUSS_TURN_CONFIGURED" not in output:
        raise SystemExit("Odoo did not confirm the TURN configuration.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kubeconfig", required=True)
    parser.add_argument("--namespace", required=True)
    parser.add_argument("--database", default="hutieu")
    parser.add_argument("--host", help="Private cluster address reachable by web and mobile clients")
    parser.add_argument("--public-host", help="Tên miền/IP công khai trỏ tới service TURN (ClusterIP)")
    parser.add_argument("--public-port", type=int, help="Cổng TCP công khai hạ tầng đã trỏ vào service TURN")
    options = parser.parse_args()
    base = ["kubectl", "--kubeconfig", options.kubeconfig, "-n", options.namespace]
    user, password = credentials(base)
    kubectl(base, "apply", "-f", str(Path(__file__).with_name("discuss-turn.yaml")))
    kubectl(base, "rollout", "status", f"deploy/{NAME}", "--timeout=90s")
    if options.public_host and options.public_port:
        host, port = relay_endpoint(base, options.public_host, options.public_port)
    else:
        host, port = relay_endpoint(base, options.host)
    register_odoo(base, options.database, host, port, user, password)
    print(f"Discuss TURN configured on the private cluster (TCP port {port}).")


if __name__ == "__main__":
    main()
