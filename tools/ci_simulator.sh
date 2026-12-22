#!/bin/bash
# Prints the biggest iPhone simulator this Mac has, as SIM=<id> and SIM_NAME=<name>.
xcrun simctl list devices available --json | python3 -c '
import json, sys
runtimes = json.load(sys.stdin)["devices"]
ios = sorted((k for k in runtimes if ".iOS-" in k), key=lambda k: [int(x) for x in k.split(".iOS-")[1].split("-")])
for k in reversed(ios):
    phones = [d for d in runtimes[k] if d["name"].startswith("iPhone")]
    if phones:
        rank = lambda d: (0 if "Pro Max" in d["name"] else 1 if " Pro" in d["name"] else 2,
                          [-int(t) if t.isdigit() else 0 for t in d["name"].split()])
        best = min(phones, key=rank)
        print("SIM=" + best["udid"]); print("SIM_NAME=" + best["name"]); break
'
