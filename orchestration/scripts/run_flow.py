#!/usr/bin/env python3
"""
Lance un flow Kestra par son API et suit l'exécution jusqu'à la fin (utilisé par « make ingest »).
Uniquement la bibliothèque standard de Python : rien à installer.

    python orchestration/scripts/run_flow.py ingest_ucdp_ged ged_version=26.1

Variables lues dans l'environnement (le Makefile les prend dans .env) :
KESTRA_URL (défaut http://localhost:8080), KESTRA_USER, KESTRA_PASSWORD.
"""

from __future__ import annotations

import base64
import json
import os
import sys
import time
import urllib.error
import urllib.request
import uuid

NAMESPACE = "justice.rdc"
TENANT = "main"
TERMINAL = {"SUCCESS", "WARNING", "FAILED", "KILLED", "CANCELLED"}


def _request(method: str, url: str, body: bytes | None = None, content_type: str | None = None) -> dict:
    req = urllib.request.Request(url, data=body, method=method)
    user, password = os.getenv("KESTRA_USER", ""), os.getenv("KESTRA_PASSWORD", "")
    if user:
        token = base64.b64encode(f"{user}:{password}".encode()).decode()
        req.add_header("Authorization", f"Basic {token}")
    if content_type:
        req.add_header("Content-Type", content_type)
    with urllib.request.urlopen(req, timeout=60) as resp:
        return json.loads(resp.read().decode() or "{}")


def _multipart(fields: dict[str, str]) -> tuple[bytes, str]:
    boundary = uuid.uuid4().hex
    parts = []
    for name, value in fields.items():
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n')
    parts.append(f"--{boundary}--\r\n")
    return "".join(parts).encode(), f"multipart/form-data; boundary={boundary}"


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__)
        return 2
    flow_id, inputs = argv[0], dict(a.split("=", 1) for a in argv[1:])
    base = os.getenv("KESTRA_URL", "http://localhost:8080").rstrip("/")
    api = f"{base}/api/v1/{TENANT}"

    body, ctype = _multipart(inputs)
    try:
        execution = _request("POST", f"{api}/executions/{NAMESPACE}/{flow_id}", body, ctype)
    except urllib.error.HTTPError as exc:
        print(f"Kestra a refusé la demande ({exc.code}) : {exc.read().decode()[:500]}")
        return 1
    except urllib.error.URLError as exc:
        print(f"Kestra ne répond pas sur {base} ({exc.reason}). Lancez d'abord : make up")
        return 1

    exec_id = execution["id"]
    print(f"Exécution {exec_id} lancée. Suivi en direct : {base}/ui/{TENANT}/executions/{NAMESPACE}/{flow_id}/{exec_id}")
    last = None
    while True:
        time.sleep(10)
        state = _request("GET", f"{api}/executions/{exec_id}")["state"]["current"]
        if state != last:
            print(f"  état : {state}")
            last = state
        if state in TERMINAL:
            return 0 if state in {"SUCCESS", "WARNING"} else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
