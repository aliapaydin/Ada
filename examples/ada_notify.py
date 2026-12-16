"""Raspberry Pi'deki agent'lardan Ada'ya bildirim gönderme örneği.

Kullanım:
    from ada_notify import ada
    ada("Yeni mail", "Haftalık rapor geldi", app="Outlook agent", icon="envelope.fill")
"""
import json
import urllib.request

ADA_HOST = "MacBook-Air.local"   # Mac'inin ağdaki adı ya da IP'si
ADA_PORT = 7777
ADA_TOKEN = None                  # defaults ile token koyduysan buraya yaz


def ada(title, body=None, app=None, icon=None, host=ADA_HOST, port=ADA_PORT, token=ADA_TOKEN):
    payload = {"title": title, "body": body, "app": app, "icon": icon}
    payload = {k: v for k, v in payload.items() if v is not None}
    req = urllib.request.Request(
        f"http://{host}:{port}/",
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    if token:
        req.add_header("X-Ada-Token", token)
    try:
        with urllib.request.urlopen(req, timeout=3) as r:
            return r.status == 200
    except OSError:
        return False  # Mac uyuyorsa sessizce geç


if __name__ == "__main__":
    ok = ada("Merhaba Ada 👋", "Raspberry Pi'den test", app="Pi", icon="cpu")
    print("gönderildi" if ok else "ulaşılamadı")
