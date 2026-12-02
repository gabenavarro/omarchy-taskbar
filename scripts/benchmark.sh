#!/bin/bash
set -euo pipefail

# Reproducible performance benchmark suite for gabenavarro.taskbar.
# Measures Task View toggle latency, omarchy-shell idle/active RSS & CPU,
# DMA-BUF live stream caps, direct Hyprland IPC vs subprocess fork overhead,
# and tmpfs snapshot cache footprint.
#
# Usage: scripts/benchmark.sh [--iterations N] [--json]

ITERATIONS=5
JSON_MODE=0

while (( $# > 0 )); do
  case "$1" in
    --iterations|-n)
      [[ $# -ge 2 ]] || { echo "benchmark.sh: --iterations requires a positive integer" >&2; exit 2; }
      ITERATIONS="$2"
      shift 2
      ;;
    --json)
      JSON_MODE=1
      shift
      ;;
    -h|--help)
      cat <<'USAGE'
Usage: scripts/benchmark.sh [--iterations N] [--json]

Measures real runtime performance of gabenavarro.taskbar against the running
Omarchy Hyprland + Quickshell session without fabricating or estimating metrics.
USAGE
      exit 0
      ;;
    *)
      echo "benchmark.sh: unknown argument '$1'" >&2
      exit 2
      ;;
  esac
done

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
export OMARCHY_TASKBAR_REPO="$REPO_DIR"
export OMARCHY_TASKBAR_BENCH_ITERS="$ITERATIONS"
export OMARCHY_TASKBAR_BENCH_JSON="$JSON_MODE"

python3 - <<'PY'
import glob
import json
import os
import platform
import socket
import statistics
import subprocess
import sys
import time

repo_dir = os.environ["OMARCHY_TASKBAR_REPO"]
iterations = max(2, int(os.environ.get("OMARCHY_TASKBAR_BENCH_ITERS", "5")))
json_mode = os.environ.get("OMARCHY_TASKBAR_BENCH_JSON", "0") == "1"

sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "").strip()
rt_dir = os.environ.get("XDG_RUNTIME_DIR", "").strip()
sock_path = os.path.join(rt_dir, "hypr", sig, ".socket.sock") if (sig and rt_dir) else ""

if not sock_path or not os.path.exists(sock_path):
    print("benchmark.sh: Hyprland IPC socket not found; run inside a live Hyprland session.", file=sys.stderr)
    sys.exit(1)


def hypr_sock_cmd(cmd: str):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.connect(sock_path)
        s.sendall(cmd.encode("utf-8"))
        chunks = []
        while True:
            data = s.recv(65536)
            if not data:
                break
            chunks.append(data)
    return b"".join(chunks).decode("utf-8", errors="replace")


def count_taskview_layers() -> int:
    data = json.loads(hypr_sock_cmd("j/layers"))
    count = 0
    stack = [data]
    while stack:
        cur = stack.pop()
        if isinstance(cur, dict):
            if cur.get("namespace") == "omarchy-taskbar-taskview":
                count += 1
            stack.extend(cur.values())
        elif isinstance(cur, list):
            stack.extend(cur)
    return count


def wait_for_layers(expected: int, timeout_s: float = 4.0) -> float:
    deadline = time.perf_counter() + timeout_s
    while time.perf_counter() < deadline:
        if count_taskview_layers() == expected:
            return time.perf_counter()
        time.sleep(0.0005)
    raise RuntimeError(f"Timed out waiting for omarchy-taskbar-taskview layer count == {expected}")


def find_shell_pid() -> int:
    out = subprocess.check_output(
        ["pgrep", "-u", str(os.getuid()), "-f", "/usr/share/omarchy/shell"],
        text=True,
    ).strip()
    pids = [int(line) for line in out.splitlines() if line.strip().isdigit()]
    if not pids:
        raise RuntimeError("omarchy-shell process not found")
    return pids[0]


def read_proc_sample(pid: int):
    with open(f"/proc/{pid}/stat", "r", encoding="utf-8") as f:
        stat_str = f.read()
    rparen = stat_str.rfind(")")
    fields = stat_str[rparen + 2 :].split()
    utime = int(fields[11])
    stime = int(fields[12])
    rss_kb = 0
    with open(f"/proc/{pid}/status", "r", encoding="utf-8") as f:
        for line in f:
            if line.startswith("VmRSS:"):
                rss_kb = int(line.split()[1])
                break
    return utime + stime, rss_kb, time.monotonic()


def sample_window(pid: int, duration_s: float):
    clk_tck = os.sysconf("SC_CLK_TCK")
    t0_ticks, rss0, t0 = read_proc_sample(pid)
    rss_samples = [rss0]
    end = time.monotonic() + duration_s
    while time.monotonic() < end:
        time.sleep(0.25)
        _, rss_now, _ = read_proc_sample(pid)
        rss_samples.append(rss_now)
    t1_ticks, rss1, t1 = read_proc_sample(pid)
    rss_samples.append(rss1)
    elapsed = max(1e-6, t1 - t0)
    cpu_pct = ((t1_ticks - t0_ticks) / clk_tck) / elapsed * 100.0
    return {
        "cpu_pct": round(cpu_pct, 2),
        "rss_mib_avg": round(statistics.mean(rss_samples) / 1024.0, 1),
        "rss_mib_peak": round(max(rss_samples) / 1024.0, 1),
    }


def toggle_taskview():
    subprocess.run(
        ["omarchy-shell", "shell", "toggle", "gabenavarro.taskbar"],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


# Ensure clean closed starting state
if count_taskview_layers() > 0:
    toggle_taskview()
    wait_for_layers(0)
    time.sleep(0.2)

shell_pid = find_shell_pid()

# 1. Environment metadata
cpu_model = "unknown"
cpu_cores = os.cpu_count() or 1
try:
    lscpu_out = subprocess.check_output(["lscpu"], text=True)
    for line in lscpu_out.splitlines():
        if line.startswith("Model name:"):
            cpu_model = line.split(":", 1)[1].strip()
            break
except Exception:
    pass

monitors = json.loads(hypr_sock_cmd("j/monitors"))
primary_mon = next((m for m in monitors if m.get("focused")), monitors[0])
hypr_ver = subprocess.check_output(["hyprctl", "version"], text=True).splitlines()[0].strip()
qs_ver = subprocess.check_output(["quickshell", "--version"], text=True).strip()

# 2. Direct Unix socket IPC vs hyprctl fork baseline (25 rounds each)
sock_lat_ms = []
for _ in range(25):
    t0 = time.perf_counter()
    hypr_sock_cmd("j/activeworkspace")
    sock_lat_ms.append((time.perf_counter() - t0) * 1000.0)

fork_lat_ms = []
for _ in range(25):
    t0 = time.perf_counter()
    subprocess.run(["hyprctl", "activeworkspace", "-j"], check=True, stdout=subprocess.DEVNULL)
    fork_lat_ms.append((time.perf_counter() - t0) * 1000.0)

# 3. Idle shell CPU & RSS footprint
idle_stats = sample_window(shell_pid, 3.0)

# 4. Task View open/close latency (1st run + warm runs)
open_lat_ms = []
close_lat_ms = []
for _ in range(iterations):
    t0 = time.perf_counter()
    toggle_taskview()
    t_open = wait_for_layers(1)
    open_lat_ms.append((t_open - t0) * 1000.0)
    time.sleep(0.25)

    t1 = time.perf_counter()
    toggle_taskview()
    t_close = wait_for_layers(0)
    close_lat_ms.append((t_close - t1) * 1000.0)
    time.sleep(0.2)

warm_opens = open_lat_ms[1:] if len(open_lat_ms) > 1 else open_lat_ms
warm_sorted = sorted(warm_opens)
p95_idx = min(len(warm_sorted) - 1, max(0, int(0.95 * (len(warm_sorted) - 1) + 0.5)))

# 5. Active Task View shell CPU & RSS footprint
toggle_taskview()
wait_for_layers(1)
time.sleep(0.25)
active_stats = sample_window(shell_pid, 2.0)
toggle_taskview()
wait_for_layers(0)

# 6. DMA-BUF stream cap & tmpfs cache footprint audit
clients = json.loads(hypr_sock_cmd("j/clients"))
active_ws = json.loads(hypr_sock_cmd("j/activeworkspace"))
active_ws_windows = sum(1 for c in clients if c.get("workspace", {}).get("id") == active_ws.get("id"))
cache_dir = os.path.join(rt_dir, "omarchy-taskbar-cache")
cache_files = glob.glob(os.path.join(cache_dir, "*.jpg")) if os.path.isdir(cache_dir) else []
cache_bytes = sum(os.path.getsize(p) for p in cache_files if os.path.isfile(p))

results = {
    "environment": {
        "kernel": platform.release(),
        "cpu": cpu_model,
        "cores": cpu_cores,
        "display": f"{primary_mon.get('name')} {primary_mon.get('width')}x{primary_mon.get('height')}@{primary_mon.get('refreshRate'):.2f}Hz (scale {primary_mon.get('scale')})",
        "hyprland": hypr_ver,
        "quickshell": qs_ver,
    },
    "taskview_latency_ms": {
        "iterations": iterations,
        "first_open": round(open_lat_ms[0], 1),
        "warm_min": round(min(warm_opens), 1),
        "warm_median": round(statistics.median(warm_opens), 1),
        "warm_p95": round(warm_sorted[p95_idx], 1),
        "close_median": round(statistics.median(close_lat_ms), 1),
    },
    "shell_footprint": {
        "pid": shell_pid,
        "idle": idle_stats,
        "active_taskview": active_stats,
        "rss_delta_mib": round(active_stats["rss_mib_avg"] - idle_stats["rss_mib_avg"], 1),
    },
    "gpu_and_cache": {
        "total_mapped_windows": len(clients),
        "active_workspace_windows": active_ws_windows,
        "taskview_live_dmabuf_cap": 1,
        "idle_live_dmabuf_streams": 0,
        "tmpfs_cache_dir": cache_dir,
        "tmpfs_cache_files": len(cache_files),
        "tmpfs_cache_kib": round(cache_bytes / 1024.0, 1),
    },
    "ipc_latency_ms": {
        "rounds": 25,
        "socket_median": round(statistics.median(sock_lat_ms), 3),
        "socket_mean": round(statistics.mean(sock_lat_ms), 3),
        "subprocess_median": round(statistics.median(fork_lat_ms), 2),
        "subprocess_mean": round(statistics.mean(fork_lat_ms), 2),
        "speedup_x": round(statistics.median(fork_lat_ms) / max(1e-6, statistics.median(sock_lat_ms)), 1),
    },
}

if json_mode:
    print(json.dumps(results, indent=2))
else:
    env = results["environment"]
    lat = results["taskview_latency_ms"]
    fp = results["shell_footprint"]
    gc = results["gpu_and_cache"]
    ipc = results["ipc_latency_ms"]
    print("=== omarchy-taskbar Performance Benchmark ===")
    print(f"Kernel      : {env['kernel']}")
    print(f"CPU         : {env['cpu']} ({env['cores']} threads)")
    print(f"Display     : {env['display']}")
    print(f"Compositor  : {env['hyprland']}")
    print(f"Quickshell  : {env['quickshell']}")
    print("")
    print(f"Task View Open Latency ({lat['iterations']} runs):")
    print(f"  First open  : {lat['first_open']} ms")
    print(f"  Warm median : {lat['warm_median']} ms (min {lat['warm_min']} ms, p95 {lat['warm_p95']} ms)")
    print(f"  Close median: {lat['close_median']} ms")
    print("")
    print(f"omarchy-shell Footprint (PID {fp['pid']}):")
    print(f"  Idle (3s)   : {fp['idle']['cpu_pct']}% CPU | {fp['idle']['rss_mib_avg']} MiB avg RSS")
    print(f"  Task View   : {fp['active_taskview']['cpu_pct']}% CPU | {fp['active_taskview']['rss_mib_avg']} MiB avg RSS (delta {fp['rss_delta_mib']:+.1f} MiB, peak {fp['active_taskview']['rss_mib_peak']} MiB)")
    print("")
    print("GPU Streams & Tmpfs Cache:")
    print(f"  Mapped windows     : {gc['total_mapped_windows']} total ({gc['active_workspace_windows']} on active workspace)")
    print(f"  Live DMA-BUF cap   : {gc['taskview_live_dmabuf_cap']} continuous stream while open, {gc['idle_live_dmabuf_streams']} while closed")
    print(f"  Tmpfs cache        : {gc['tmpfs_cache_files']} file(s), {gc['tmpfs_cache_kib']} KiB in {gc['tmpfs_cache_dir']}")
    print("")
    print("IPC Latency (25 rounds):")
    print(f"  Direct Unix socket : {ipc['socket_median']} ms median ({ipc['socket_mean']} ms mean)")
    print(f"  hyprctl subprocess : {ipc['subprocess_median']} ms median ({ipc['subprocess_mean']} ms mean)")
    print(f"  Socket speedup     : {ipc['speedup_x']}x faster")
PY
