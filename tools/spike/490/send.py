#!/usr/bin/env python3
"""Spike #490: send one test mail every --every seconds (bob -> alice) and log
each send time, so phone-side "exists" times give the delivery latency.
Throwaway Stalwart only (self-signed, no certificate check)."""
import argparse, smtplib, ssl, time, json
from email.message import EmailMessage

ap = argparse.ArgumentParser()
ap.add_argument("--host", default="127.0.0.1")
ap.add_argument("--port", type=int, required=True)
ap.add_argument("--every", type=int, default=600)
ap.add_argument("--count", type=int, default=0, help="0 = forever")
ap.add_argument("--log", default="send.log")
a = ap.parse_args()
ctx = ssl.create_default_context(); ctx.check_hostname = False; ctx.verify_mode = ssl.CERT_NONE
i = 0
while a.count == 0 or i < a.count:
    i += 1
    m = EmailMessage()
    m["From"], m["To"] = "bob@envio.test", "alice@envio.test"
    m["Subject"] = f"spike-490 #{i}"
    m.set_content("probe")
    t = time.time()
    with smtplib.SMTP_SSL(a.host, a.port, context=ctx, timeout=30) as s:
        s.login("bob", "bob-secret-1")
        s.send_message(m)
    with open(a.log, "a") as f:
        f.write(json.dumps({"n": i, "sent": round(t, 3)}) + "\n")
    print(f"sent #{i} at {time.strftime('%H:%M:%S')}", flush=True)
    if a.count == 0 or i < a.count:
        time.sleep(a.every)
