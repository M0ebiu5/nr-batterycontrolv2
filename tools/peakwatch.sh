#!/usr/bin/env bash
# Live grid import from the Cerbo (Shelly 3EM grid meter) with the running
# average of the current quarter-hour - the value the grid operator bills.
# Usage: tools/peakwatch.sh   (Ctrl-C to stop)
CERBO=192.168.4.226; P=48e7da85ace7
( while true; do mosquitto_pub -h $CERBO -t R/$P/keepalive -m ''; sleep 25; done ) &
KA=$!; trap 'kill $KA 2>/dev/null' EXIT
mosquitto_sub -h $CERBO -v -t "N/$P/grid/40/Ac/+/Power" -t "N/$P/system/0/Dc/Battery/Power" |
python3 -Iuc '
import sys, json, time
ph = {"L1": 0.0, "L2": 0.0, "L3": 0.0}; bat = 0.0
qh = None; acc = 0.0; last = None; peak = 0.0; shown = 0
for line in sys.stdin:
    topic, _, payload = line.partition(" ")
    try: v = json.loads(payload).get("value")
    except Exception: continue
    if v is None: continue
    key = topic.split("/")[-2]
    if key in ph: ph[key] = float(v)
    elif "Battery" in topic: bat = float(v)
    else: continue
    now = time.time(); tot = sum(ph.values())
    q = int(now // 900)
    if q != qh:
        if qh is not None and last is not None:
            avg = acc / 900
            print("\n=== quarter-hour %s ended: avg %.2f kW ===" % (time.strftime("%H:%M", time.localtime(qh * 900)), avg / 1000))
        qh, acc, last, peak, t0 = q, 0.0, now, 0.0, now
    acc += tot * (now - last); last = now; peak = max(peak, tot)
    el = now - qh * 900
    sofar = acc / (now - t0) if now > t0 else tot   # started mid-quarter: average of what we saw
    if now - shown >= 1:
        shown = now
        sys.stdout.write("\r%s  grid %6.2f kW (L1 %5.2f L2 %5.2f L3 %5.2f)  battery %+6.2f kW  qh avg so far %5.2f kW  (%3.0f%% of qh, projected %5.2f if it stays)   " % (
            time.strftime("%H:%M:%S"), tot/1000, ph["L1"]/1000, ph["L2"]/1000, ph["L3"]/1000, bat/1000,
            sofar/1000, el/9, (sofar*el + tot*(900-el))/900/1000))
        sys.stdout.flush()
'
