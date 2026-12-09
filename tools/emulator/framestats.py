"""Scrolls the open notebook and prints the median time of each stage of a frame (ms).

Usage: python tools/emulator/framestats.py [rounds] [down]
("down" scrolls only downwards, so new parts of a long notebook keep coming into view.)
"""
import os, statistics, subprocess, sys
ADB = os.path.expandvars(r"%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe")
def sh(c): return subprocess.run([ADB, "shell", c], capture_output=True, text=True).stdout
sh("dumpsys gfxinfo com.tali.notes reset")
down = "down" in sys.argv
for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 3):
    sh("input touchscreen swipe 700 650 700 250 1200")
    if not down: sh("input touchscreen swipe 700 250 700 650 1200")
out = sh("dumpsys gfxinfo com.tali.notes framestats")
rows, head = [], None
for line in out.splitlines():
    if line.startswith("Flags,"):
        head = line.strip().strip(",").split(",")
    elif head and line and line[0].isdigit() and "," in line:
        v = line.strip().strip(",").split(",")
        if len(v) >= len(head) and v[0] == "0":
            rows.append(dict(zip(head, map(int, v))))
def stage(a, b): return [(r[b] - r[a]) / 1e6 for r in rows if r[a] and r[b] and r[b] >= r[a]]
stages = [("input", "HandleInputStart", "AnimationStart"), ("animation", "AnimationStart", "PerformTraversalsStart"),
          ("layout", "PerformTraversalsStart", "DrawStart"), ("record", "DrawStart", "SyncQueued"),
          ("sync", "SyncStart", "IssueDrawCommandsStart"), ("issue", "IssueDrawCommandsStart", "SwapBuffers"),
          ("gpu", "SwapBuffers", "FrameCompleted"), ("total", "IntendedVsync", "FrameCompleted")]
print(f"frames {len(rows)}")
for name, a, b in stages:
    d = stage(a, b)
    if d: print(f"{name:10s} median {statistics.median(d):6.1f}  p90 {sorted(d)[len(d)*9//10]:6.1f}")

if "slow" in sys.argv:
    print("slowest frames: total / issue / gpu / gap before the frame started")
    for r in sorted(rows, key=lambda r: r["FrameCompleted"] - r["IntendedVsync"])[-12:]:
        t = (r["FrameCompleted"] - r["IntendedVsync"]) / 1e6
        print(f"  {t:6.1f}  issue {(r['SwapBuffers'] - r['IssueDrawCommandsStart']) / 1e6:5.1f}  gpu {(r['FrameCompleted'] - r['SwapBuffers']) / 1e6:5.1f}  start {(r['HandleInputStart'] - r['IntendedVsync']) / 1e6:5.1f}  draw {(r['SyncQueued'] - r['DrawStart']) / 1e6:5.1f}")
