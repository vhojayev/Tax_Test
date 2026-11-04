#!/usr/bin/env python3
"""Remote SNI-blocking probe for Turkmenistan's bi-directional censor.

Method (Nourin et al., WWW '23, "Measuring and Evading Turkmenistan's Internet
Censorship"): the censor injects TCP RSTs for a blocked SNI regardless of whether
the destination host answers. A single PSH+ACK carrying a TLS ClientHello does not
trigger an RST by itself, but it arms "residual censorship" on the 4-tuple; any
non-RST packet sent 5-29 s later on the same 4-tuple then draws an injected RST.
Injected packets carry IP.ID == 30000 and an initial TTL of 128.

This tells you whether a hostname (SNI) is on the blocklist. It does NOT tell you
whether your own server's IP is blocked, throttled, or actively probed.

Needs root (raw sockets) and a machine that can send arbitrary TCP packets, so run
it from a VPS, not a sandbox that proxies outbound traffic.

Usage:
  sudo python3 probe.py targets.txt snis.txt [--port 443] [--wait 10]
  sudo python3 probe.py --selftest
"""
import argparse, os, random, struct, sys, threading, time
from collections import defaultdict

from scapy.all import IP, TCP, Raw, AsyncSniffer, send, conf

CENSOR_IPID = 30000


# --------------------------------------------------------------------------- TLS
def _ext(t, body):
    return struct.pack("!HH", t, len(body)) + body


def client_hello(sni: str) -> bytes:
    """A browser-shaped TLS ClientHello carrying `sni`. Not a valid handshake
    (random key share) but parses like one, which is all a DPI box needs."""
    rnd = os.urandom
    name = sni.encode()
    sn = struct.pack("!BH", 0, len(name)) + name
    exts = b"".join([
        _ext(0, struct.pack("!H", len(sn)) + sn),                         # server_name
        _ext(10, struct.pack("!H", 6) + struct.pack("!3H", 29, 23, 24)),  # groups
        _ext(11, b"\x01\x00"),                                            # ec_point_formats
        _ext(13, struct.pack("!H", 8) + struct.pack("!4H", 0x0403, 0x0804, 0x0401, 0x0503)),
        _ext(16, struct.pack("!H", 14) + b"\x02h2\x08http/1.1"),          # ALPN
        _ext(43, b"\x04\x03\x04\x03\x03"),                                # supported_versions
        _ext(45, b"\x01\x01"),                                            # psk modes
        _ext(51, struct.pack("!H", 36) + struct.pack("!HH", 29, 32) + rnd(32)),  # key_share
    ])
    suites = struct.pack("!15H", 0x1301, 0x1302, 0x1303, 0xC02B, 0xC02F, 0xC02C, 0xC030,
                         0xCCA9, 0xCCA8, 0xC013, 0xC014, 0x009C, 0x009D, 0x002F, 0x0035)
    body = (b"\x03\x03" + rnd(32) + b"\x20" + rnd(32)
            + struct.pack("!H", len(suites)) + suites + b"\x01\x00"
            + struct.pack("!H", len(exts)) + exts)
    hs = b"\x01" + len(body).to_bytes(3, "big") + body
    return b"\x16\x03\x01" + struct.pack("!H", len(hs)) + hs


def parse_sni(payload: bytes):
    """Tiny parser used by the self-test (and a sanity check on client_hello)."""
    try:
        p = 5 + 4 + 2 + 32
        p += 1 + payload[p]
        p += 2 + struct.unpack("!H", payload[p:p + 2])[0]
        p += 1 + payload[p]
        end = p + 2 + struct.unpack("!H", payload[p:p + 2])[0]
        p += 2
        while p < end:
            t, l = struct.unpack("!HH", payload[p:p + 4])
            if t == 0:
                nl = struct.unpack("!H", payload[p + 7:p + 9])[0]
                return payload[p + 9:p + 9 + nl].decode()
            p += 4 + l
    except Exception:
        pass
    return None


# ----------------------------------------------------------------------- probing
def classify(pkts):
    """pkts: packets received on the probe's 4-tuple, from the target."""
    verdict = "none"
    for p in pkts:
        if not p.haslayer(TCP):
            continue
        f = int(p[TCP].flags)
        if f & 0x04:  # RST
            if p[IP].id == CENSOR_IPID:
                return "INJECTED"
            verdict = "host-rst"
        elif verdict == "none":
            verdict = "host-reply"
    return verdict


def run_pairs(jobs, wait, iface=None, settle=4.0):
    """jobs: list of (ip, port, sni). Returns {job: verdict}.
    Phase 1 sends every first packet; after `wait` seconds phase 2 sends the
    follow-up on the same 4-tuple; then we collect for `settle` seconds."""
    state = {}
    for i, (ip, port, sni) in enumerate(jobs):
        state[(ip, port, sni)] = dict(
            sport=random.randint(20000, 60000), seq=random.getrandbits(32),
            ack=random.getrandbits(32), got=[])
    by_tuple = {(key[0], key[1], st["sport"]): key for key, st in state.items()}

    def on_pkt(p):
        if p.haslayer(IP) and p.haslayer(TCP):
            k = (p[IP].src, p[TCP].sport, p[TCP].dport)
            if k in by_tuple:
                state[by_tuple[k]]["got"].append(p)

    sn = AsyncSniffer(prn=on_pkt, store=False, iface=iface)
    sn.start()
    time.sleep(0.5)
    for (ip, port, sni), st in state.items():
        payload = client_hello(sni)
        send(IP(dst=ip) / TCP(sport=st["sport"], dport=port, flags="PA",
                              seq=st["seq"], ack=st["ack"]) / Raw(payload),
             verbose=False, iface=iface)
        time.sleep(0.05)
    time.sleep(wait)
    for (ip, port, sni), st in state.items():
        send(IP(dst=ip) / TCP(sport=st["sport"], dport=port, flags="A",
                              seq=st["seq"] + 1,
                              ack=st["ack"]), verbose=False, iface=iface)
        time.sleep(0.05)
    time.sleep(settle)
    sn.stop()
    return {k: classify(st["got"]) for k, st in state.items()}


def load_snis(path):
    out = []
    for line in open(path):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        label, host = line.split(None, 1)
        out.append((label, host.strip()))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("targets", nargs="?")
    ap.add_argument("snis", nargs="?")
    ap.add_argument("--port", type=int, default=443)
    ap.add_argument("--wait", type=float, default=10.0, help="seconds between packets (must be 5-29)")
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest:
        return selftest()
    if not (a.targets and a.snis):
        ap.error("targets and snis files required")
    if not 5 <= a.wait <= 29:
        ap.error("--wait must be between 5 and 29 seconds (censor timing window)")
    ips = [l.strip() for l in open(a.targets) if l.strip() and not l.startswith("#")]
    snis = load_snis(a.snis)
    jobs = [(ip, a.port, h) for ip in ips for _l, h in snis]
    print(f"{len(jobs)} probe pairs, ~{int(a.wait + 5 + len(jobs) * 0.1)}s", file=sys.stderr)
    res = run_pairs(jobs, a.wait)

    labels = {h: l for l, h in snis}
    # an IP only counts if it is behind the censor: every control-block must fire
    # and no control-open may fire
    report = defaultdict(dict)
    usable = []
    for ip in ips:
        blocks = [res[(ip, a.port, h)] for l, h in snis if l == "control-block"]
        opens = [res[(ip, a.port, h)] for l, h in snis if l == "control-open"]
        ok = all(v == "INJECTED" for v in blocks) and not any(v == "INJECTED" for v in opens)
        print(f"{ip:16} controls: block={blocks} open={opens} -> "
              f"{'usable' if ok else 'IGNORED (not behind the filter / inconclusive)'}")
        if ok:
            usable.append(ip)
    print()
    if not usable:
        print("No usable targets. Possible causes: your host cannot send raw packets "
              "(NAT/proxy), your source IP is already banned by the censor, or the "
              "censor's behaviour has changed. Try a different VPS/provider.")
        return 1
    print(f"{'SNI':36} {'label':14} flagged/usable")
    for label, h in snis:
        if label.startswith("control"):
            continue
        n = sum(res[(ip, a.port, h)] == "INJECTED" for ip in usable)
        verdict = "BLOCKED" if n == len(usable) else ("open" if n == 0 else "MIXED")
        print(f"{h:36} {label:14} {n}/{len(usable)}  {verdict}")
    return 0


# ---------------------------------------------------------------------- selftest
def selftest():
    """Loopback end-to-end test with a fake censor, plus parser checks."""
    assert parse_sni(client_hello("www.google.com")) == "www.google.com"
    assert parse_sni(client_hello("a.b.c.run.app")) == "a.b.c.run.app"
    print("clienthello/sni parse: ok")

    from scapy.all import L3RawSocket
    conf.L3socket = L3RawSocket
    target = "127.0.0.1"
    blocked = {"youtube.com", "facebook.com", "probe-test.a.run.app"}
    armed = {}  # (sport) -> t of arming packet
    stop = threading.Event()

    def censor(p):
        if not (p.haslayer(IP) and p.haslayer(TCP) and p[IP].dst == target and p[TCP].dport == 4443):
            return
        sport = p[TCP].sport
        now = time.time()
        if p.haslayer(Raw):
            host = parse_sni(bytes(p[Raw]))
            if host in blocked:
                armed[sport] = now
        elif sport in armed and now - armed[sport] >= 5:
            send(IP(src=target, dst=target, id=CENSOR_IPID, ttl=64) /
                 TCP(sport=4443, dport=sport, flags="R", seq=0), verbose=False)

    sn = AsyncSniffer(iface="lo", prn=censor, store=False)
    sn.start()
    time.sleep(0.5)
    jobs = [(target, 4443, h) for h in
            ["youtube.com", "wikipedia.org", "probe-test.a.run.app", "www.google.com"]]
    res = run_pairs(jobs, wait=5.5, iface="lo", settle=1.5)
    sn.stop()
    for k, v in res.items():
        print(f"  {k[2]:24} {v}")
    # the local kernel also answers with its own RST (id != 30000); only the
    # id-30000 one counts as the censor
    exp = {"youtube.com": True, "wikipedia.org": False,
           "probe-test.a.run.app": True, "www.google.com": False}
    bad = {k[2]: v for k, v in res.items() if exp[k[2]] != (v == "INJECTED")}
    if bad:
        print("SELFTEST FAILED:", bad)
        return 1
    print("loopback fake-censor test: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
