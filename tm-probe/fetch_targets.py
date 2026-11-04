#!/usr/bin/env python3
"""Pick a small random sample of IPv4 addresses announced in Turkmenistan (RIPE Stat).

Usage: fetch_targets.py [-n 8] [--seed N] > targets.txt
Keep n small. Every address is a real host's IP; you are sending a few packets to each.
"""
import argparse, ipaddress, json, random, urllib.request

URL = "https://stat.ripe.net/data/country-resource-list/data.json?resource=TM"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-n", type=int, default=8)
    ap.add_argument("--seed", type=int)
    a = ap.parse_args()
    with urllib.request.urlopen(URL, timeout=30) as r:
        prefixes = json.load(r)["data"]["resources"]["ipv4"]
    rng = random.Random(a.seed)
    nets = []
    for p in prefixes:
        if "-" in p:  # RIPE sometimes returns ranges
            lo, hi = p.split("-")
            nets += ipaddress.summarize_address_range(
                ipaddress.IPv4Address(lo), ipaddress.IPv4Address(hi))
        else:
            nets.append(ipaddress.ip_network(p, strict=False))
    # weight by size so we spread across the space, but cap the weight
    weights = [min(n.num_addresses, 4096) for n in nets]
    out = set()
    while len(out) < a.n:
        n = rng.choices(nets, weights)[0]
        if n.num_addresses < 4:
            continue
        ip = n.network_address + rng.randrange(1, n.num_addresses - 1)
        out.add(str(ip))
    print("\n".join(sorted(out)))


if __name__ == "__main__":
    main()
