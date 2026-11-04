# tm-probe — remote SNI-blocklist probe for Turkmenistan

Tells you which **hostnames (SNI)** Turkmenistan's censor flags, without anyone
inside the country. Based on Nourin et al., *Measuring and Evading Turkmenistan's
Internet Censorship* (WWW '23): the censor is bi-directional and arms a 5–29 s
"residual censorship" window after seeing a blocked SNI, then injects a RST
(IP.ID 30000, TTL 128) on the next packet of that 4-tuple.

## What it can / cannot tell you
- CAN: is `www.google.com` / `*.run.app` / your decoy domain / a REALITY cover site on the list?
- CANNOT: is *your server's IP* blocked or throttled, does the censor actively probe it,
  does a long session survive. That needs a real device in the country.

## Run (from a VPS that can send raw packets — not a proxied sandbox)
    pip install scapy
    python3 fetch_targets.py -n 8 > targets.txt
    sudo python3 probe.py targets.txt snis.txt
Self-test of the logic (loopback, fake censor): `sudo python3 probe.py --selftest`

Output first validates each target (youtube.com/facebook.com must fire, wikipedia.org/yandex.ru
must not); only validated IPs count. Then one verdict per SNI: BLOCKED / open / MIXED.

## Ethics / safety
Probes go to addresses you don't control, a few packets each. Keep `-n` small, don't
loop it, and run from infrastructure unrelated to your relay (the censor may ban the
prober's IP). Results are a snapshot; blocklists change.
