# Spike #490: on-device notifier

Throwaway tooling, not for merging. Questions: see issue #490.

1. Laptop: `STALWART_NAME=envio-stalwart-spike490 STALWART_TTL=43200 crates/envio-net/tests/stalwart/up.sh`
   (12 h container). Phone and laptop must be on the same Wi-Fi; the phone
   must be **unplugged** for the sleep test (USB keeps it awake).
2. Phone: copy `probe.py` to `~/envio-spike/`, write `~/envio-spike/probe.env`
   (`PROBE_HOST=<laptop wlan ip>`, `PROBE_PORT=<IMAPS port>`, `PROBE_USER=alice`,
   `PROBE_PASS=alice-secret-1`, `PROBE_INSECURE=1`), install
   `envio-notifier-spike.service` to `~/.config/systemd/user/`, then
   `systemctl --user daemon-reload && systemctl --user enable --now envio-notifier-spike`.
3. Laptop: `python3 send.py --port <SUBMISSIONS port> --every 600 --log send.log`.
   Turn the phone screen off and leave it.
4. Afterwards: `scp` `~/.cache/envio-notifier-spike/probe.log` back and run
   `python3 report.py send.log probe.log` (latency per mail, heartbeat gaps,
   time suspended).
