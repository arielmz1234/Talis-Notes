"""Pinches the open notebook out (zooms out) and back in with two fingers through the emulator
console, then prints frame stages like framestats.py.

Usage: python tools/emulator/pinch.py [rounds] [steps]
Coordinates are the touchscreen's own 0..32767 range; the screen's middle is 16384.
"""
import os, statistics, subprocess, sys
ADB = os.path.expandvars(r"%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe")
def sh(c): return subprocess.run([ADB, "shell", c], capture_output=True, text=True).stdout
def emu(*ev): subprocess.run([ADB, "emu", "event", "send", *ev], capture_output=True)

def fingers(spread, first=False):
    ev = []
    for slot, sign in ((0, -1), (1, 1)):
        ev += [f"EV_ABS:ABS_MT_SLOT:{slot}"]
        if first: ev += [f"EV_ABS:ABS_MT_TRACKING_ID:{slot + 1}"]
        ev += [f"EV_ABS:ABS_MT_POSITION_X:{int(16384 + sign * spread)}", "EV_ABS:ABS_MT_POSITION_Y:16384",
               "EV_ABS:ABS_MT_TOUCH_MAJOR:6", "EV_ABS:ABS_MT_PRESSURE:80"]
    emu(*ev, "EV_SYN:0:0")

def lift():
    emu("EV_ABS:ABS_MT_SLOT:0", "EV_ABS:ABS_MT_TRACKING_ID:-1", "EV_ABS:ABS_MT_SLOT:1", "EV_ABS:ABS_MT_TRACKING_ID:-1", "EV_SYN:0:0")

def pinch(a, b, steps):
    fingers(a, first=True)
    for i in range(1, steps + 1):
        fingers(a + (b - a) * i / steps)
    lift()

sh("dumpsys gfxinfo com.tali.notes reset")
steps = int(sys.argv[2]) if len(sys.argv) > 2 else 40
for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 2):
    pinch(12000, 2500, steps)
    pinch(2500, 12000, steps)
out = sh("dumpsys gfxinfo com.tali.notes framestats")
rows, head = [], None
for line in out.splitlines():
    if line.startswith("Flags,"):
        head = line.strip().strip(",").split(",")
    elif head and line and line[0].isdigit() and "," in line:
        v = line.strip().strip(",").split(",")
        if len(v) >= len(head) and v[0] == "0":
            rows.append(dict(zip(head, map(int, v))))
tot = sorted((r["FrameCompleted"] - r["IntendedVsync"]) / 1e6 for r in rows)
if tot:
    print(f"frames {len(tot)}  median {statistics.median(tot):.1f}  p90 {tot[len(tot)*9//10]:.1f}  max {tot[-1]:.1f}  over 33 ms: {sum(t > 33 for t in tot)}")
def stage(a, b): return sorted((r[b] - r[a]) / 1e6 for r in rows if r[a] and r[b] and r[b] >= r[a])
for name, a, b in [("start", "IntendedVsync", "HandleInputStart"), ("input", "HandleInputStart", "AnimationStart"), ("anim", "AnimationStart", "PerformTraversalsStart"), ("layout", "PerformTraversalsStart", "DrawStart"), ("record", "DrawStart", "SyncQueued"), ("syncwait", "SyncQueued", "SyncStart"), ("sync", "SyncStart", "IssueDrawCommandsStart"), ("issue", "IssueDrawCommandsStart", "SwapBuffers"), ("gpu", "SwapBuffers", "FrameCompleted")]:
    d = stage(a, b)
    if d: print(f"  {name:7s} median {statistics.median(d):6.1f}  p90 {d[len(d)*9//10]:6.1f}  max {d[-1]:6.1f}")
