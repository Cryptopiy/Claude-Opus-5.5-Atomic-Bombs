"""Atomic Bombs 3.4 launcher. One rendering session per folder, with CPU and memory monitoring."""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

import psutil

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = os.path.join(ROOT, "AtomicBombs.console.exe")
LOCK_ROOT = ROOT
RENDER_LOCK = os.path.join(LOCK_ROOT, "tools", ".render.lock")
HEADLESS_LOCKS = [os.path.join(LOCK_ROOT, "tools", ".headless.lock.%d" % i) for i in range(2)]
ERR_PATTERNS = ("SCRIPT ERROR", "ERROR:", "Parse Error", "SHADER ERROR")
ERR_IGNORE = ("Unreferenced static string", "RID allocations", "PagedAllocator", "ObjectDB instances leaked",
              "resources still in use at exit", "Pages in use exist at exit")
# a parse / compile failure of a script: the run cannot be valid, stop it a few seconds later
FATAL_PATTERNS = ["Parse Error:", "Compile Error:", "Failed to compile depended scripts", "Failed to load script"]


def _lock_alive(path: str) -> bool:
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
        pid = int(data.get("pid", -1))
    except (OSError, ValueError, json.JSONDecodeError):
        # unreadable / half-written lock: treat as alive for a short grace period
        try:
            return time.time() - os.path.getmtime(path) < 10.0
        except OSError:
            return False
    if pid <= 0 or not psutil.pid_exists(pid):
        return False
    try:
        p = psutil.Process(pid)
        return p.is_running() and p.status() != psutil.STATUS_ZOMBIE
    except psutil.Error:
        return False


def _try_create(path: str, purpose: str) -> bool:
    try:
        fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
    except FileExistsError:
        return False
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump({"pid": os.getpid(), "purpose": purpose, "since": time.strftime("%Y-%m-%dT%H:%M:%S")}, f)
    return True


def acquire(paths: list[str], purpose: str, wait_s: float = 7200.0) -> str:
    t0 = time.time()
    announced = False
    while True:
        for p in paths:
            if _try_create(p, purpose):
                return p
            if not _lock_alive(p):
                try:
                    os.remove(p)
                except OSError:
                    pass
                if _try_create(p, purpose):
                    return p
        if not announced:
            holders = []
            for p in paths:
                try:
                    holders.append(open(p, encoding="utf-8").read())
                except OSError:
                    pass
            print("LOCK waiting for", paths, holders, flush=True)
            announced = True
        if time.time() - t0 > wait_s:
            raise TimeoutError("lock wait timed out: %s" % paths)
        time.sleep(2.0)


def release(path: str) -> None:
    try:
        with open(path, "r", encoding="utf-8") as f:
            if int(json.load(f).get("pid", -1)) != os.getpid():
                return
        os.remove(path)
    except (OSError, ValueError, json.JSONDecodeError):
        pass


def export_path(args: list[str], cwd: str) -> Path | None:
    """The editor does not run our main scene or print READY on a release build."""
    opts = args[:args.index("--")] if "--" in args else args
    for mode in ("--export-release", "--export-debug"):
        if mode in opts:
            i = opts.index(mode)
            if i + 2 < len(opts):
                return (Path(cwd) / opts[i + 2]).resolve()
    return None


def file_version(path: Path | None) -> tuple[int, int]:
    if path:
        try:
            st = path.stat()
            return st.st_mtime_ns, st.st_size
        except FileNotFoundError:
            pass
    return 0, 0


def vram_used_gb() -> float:
    try:
        out = subprocess.run([os.path.join(os.environ.get("SystemRoot", "C:" + os.sep + "Windows"), "System32", "nvidia-smi.exe"), "--query-gpu=memory.used", "--format=csv,noheader,nounits"],
                             capture_output=True, text=True, timeout=5).stdout
        return float(out.strip().splitlines()[0]) / 1024.0
    except Exception:
        return 0.0


def kill_tree(proc: psutil.Process) -> None:
    try:
        kids = proc.children(recursive=True)
    except psutil.Error:
        kids = []
    for k in kids + [proc]:
        try:
            k.kill()
        except psutil.Error:
            pass


def reserve_desktop(owned: list[psutil.Process], seen: set[int], benchmark: bool) -> None:
    """Include the console launcher's GUI child and keep its desktop priority."""
    if benchmark or os.name != "nt":
        return
    for p in owned:
        try:
            # Windows may promote a new foreground graphics process after
            # initialization, which makes the next driver compilation expensive
            # for other applications. Only our own render may be demoted.
            if p.nice() not in (psutil.BELOW_NORMAL_PRIORITY_CLASS, psutil.IDLE_PRIORITY_CLASS):
                p.nice(psutil.BELOW_NORMAL_PRIORITY_CLASS)
            if p.pid in seen:
                continue
            allowed = p.cpu_affinity()
            # Limit the game to ten logical CPUs on large systems.
            # An inherited affinity mask may already have the requested limit.
            if len(allowed) > 10:
                p.cpu_affinity(allowed[-10:])
            seen.add(p.pid)
        except psutil.Error:
            pass


def main() -> int:
    argv = sys.argv[1:]
    if "--" in argv:
        i = argv.index("--")
        own, gargs = argv[:i], argv[i + 1:]
    else:
        own, gargs = argv, []
    ap = argparse.ArgumentParser()
    ap.add_argument("--log", default="")
    ap.add_argument("--timeout", type=float, default=900.0)
    ap.add_argument("--idle-log-timeout", type=float, default=0.0,
                    help="Optional stall limit for automated captures that report every frame group")
    ap.add_argument("--purpose", default="godot run")
    ap.add_argument("--uncapped", action="store_true")
    ap.add_argument("--min_free_gb", type=float, default=min(16.0, max(2.0, psutil.virtual_memory().total / 2**32)))
    ap.add_argument("--max_vram_gb", type=float, default=9.0)
    ap.add_argument("--max_rss_gb", type=float, default=10.0)
    ap.add_argument("--cwd", default=ROOT)
    a = ap.parse_args(own)
    headless = "--headless" in gargs
    if headless and a.uncapped:
        ap.error("Only windowed benchmarks use --uncapped")
    if a.timeout < 0 or a.idle_log_timeout < 0:
        ap.error("Timeout must be non-negative")
    target = export_path(gargs, a.cwd)
    previous = file_version(target)
    trace = "--trace_boot" in gargs
    if not headless and not a.uncapped and "--max-fps" not in gargs:
        gargs = ["--max-fps", "120"] + gargs
    log = a.log or os.path.join(ROOT, "logs", "godot_%d.log" % int(time.time()))
    os.makedirs(os.path.dirname(os.path.abspath(log)), exist_ok=True)
    try:
        lock = acquire(HEADLESS_LOCKS if headless else [RENDER_LOCK], a.purpose, wait_s=1.0)
    except TimeoutError:
        print("Another game session is already running. Close it before you start a new one.")
        return 2
    reserved: list[str] = []
    killed = "-"
    code = -1
    peak_rss = peak_vram = 0.0
    min_free = psutil.virtual_memory().available / 2**30
    try:
        # Reserve both test slots for the full benchmark. Merely seeing an
        # empty queue leaves a race with any newly submitted headless job.
        if a.uncapped:
            for slot in HEADLESS_LOCKS:
                reserved.append(acquire([slot], a.purpose + " (isolated)"))
        with open(log, "w", encoding="utf-8", errors="replace") as lf:
            # The engine consumes --audio-driver before game code can see
            # it. Mark intentional silent captures only in this child's env.
            env = os.environ.copy()
            if any(v == "--audio-driver" and gargs[i + 1].lower() == "dummy"
                   for i, v in enumerate(gargs[:-1])):
                env["AB_SILENT_CAPTURE"] = "1"
            child = subprocess.Popen([GODOT] + gargs, cwd=a.cwd, stdout=lf,
                                     stderr=subprocess.STDOUT, env=env)
            proc = psutil.Process(child.pid)
            seen: set[int] = set()
            reserve_desktop([proc], seen, a.uncapped)
            # record the child in the lock so other runners see who renders
            try:
                with open(lock, "w", encoding="utf-8") as f:
                    json.dump({"pid": os.getpid(), "child": child.pid, "purpose": a.purpose,
                               "since": time.strftime("%Y-%m-%dT%H:%M:%S")}, f)
            except OSError:
                pass
            t0 = time.time()
            vram_hits = 0
            # a script that fails to parse or compile leaves Godot running a broken scene until the timeout,
            # holding the render lock for everybody: stop such runs early
            watch_fatal = "--import" not in gargs
            last_growth = time.monotonic()
            last_bytes = -1
            fatal_at = 0.0
            log_pos = 0
            if trace:
                with open(log + ".samples.csv", "w", encoding="utf-8") as tf:
                    tf.write("elapsed_s,cpu_s,rss_gib,vram_gib,free_gib,threads\n")
            while child.poll() is None:
                time.sleep(1.0)
                free_gb = psutil.virtual_memory().available / 2**30
                cpu = threads = 0
                try:
                    owned = [proc] + proc.children(recursive=True)
                    reserve_desktop(owned, seen, a.uncapped)
                    rss = sum(p.memory_info().rss for p in owned) / 2**30
                    if trace:
                        for p in owned:
                            cost = p.cpu_times()
                            cpu += cost.user + cost.system
                            threads += p.num_threads()
                except psutil.Error:
                    rss = 0.0
                vr = vram_used_gb() if not headless else 0.0
                if trace:
                    with open(log + ".samples.csv", "a", encoding="utf-8") as tf:
                        tf.write(f"{time.time()-t0:.2f},{cpu:.2f},{rss:.3f},{vr:.3f},{free_gb:.3f},{threads}\n")
                peak_rss = max(peak_rss, rss)
                peak_vram = max(peak_vram, vr)
                min_free = min(min_free, free_gb)
                vram_hits = vram_hits + 1 if vr > a.max_vram_gb else 0
                reason = ""
                if a.idle_log_timeout:
                    try:
                        current_bytes = os.stat(log).st_size
                    except OSError:
                        current_bytes = last_bytes
                    if current_bytes != last_bytes:
                        last_growth = time.monotonic()
                        last_bytes = current_bytes
                if free_gb < a.min_free_gb:
                    reason = "free RAM %.1f GB < %.1f" % (free_gb, a.min_free_gb)
                elif vram_hits >= 3:
                    reason = "VRAM %.1f GB > %.1f" % (vr, a.max_vram_gb)
                elif rss > a.max_rss_gb:
                    reason = "child RSS %.1f GB > %.1f" % (rss, a.max_rss_gb)
                elif a.timeout and time.time() - t0 > a.timeout:
                    reason = "timeout %.0f s" % a.timeout
                elif a.idle_log_timeout and time.monotonic() - last_growth > a.idle_log_timeout:
                    reason = "automated log stalled %.0f s" % a.idle_log_timeout
                elif watch_fatal:
                    try:
                        with open(log, "r", encoding="utf-8", errors="replace") as rf:
                            rf.seek(log_pos)
                            chunk = rf.read()
                            log_pos = rf.tell()
                    except OSError:
                        chunk = ""
                    if fatal_at == 0.0 and any(p in chunk for p in FATAL_PATTERNS):
                        fatal_at = time.time()
                    if fatal_at > 0.0 and time.time() - fatal_at > 8.0:
                        reason = "fatal script error in the log"
                if reason:
                    killed = reason
                    kill_tree(proc)
                    print("WATCHDOG killed own Godot pid %d: %s" % (child.pid, reason), flush=True)
                    with open(os.path.join(ROOT, "docs", "v2", "WATCHDOG.log"), "a", encoding="utf-8") as wl:
                        wl.write("%s pid=%d purpose=%s reason=%s\n" % (time.strftime("%Y-%m-%dT%H:%M:%S"),
                                                                     child.pid, a.purpose, reason))
                    break
            code = child.wait()
    finally:
        for slot in reversed(reserved):
            release(slot)
        release(lock)
    ready = 0
    errors = []
    import_complete = False
    with open(log, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            if "READY" in line:
                ready = 1
            if "DONE" in line and "loading_editor_layout" in line:
                import_complete = True
            if line.lstrip().startswith("FAIL"):
                errors.append(line.rstrip())
            if any(p in line for p in ERR_PATTERNS) and not any(x in line for x in ERR_IGNORE):
                errors.append(line.rstrip())
    # Editor-only imports never execute the project. Verify the engine's own last import task.
    if "--import" in gargs and import_complete and code == 0 and not errors and killed == "-":
        print("IMPORT completed editor scan")
        ready = 1
    if target:
        current = file_version(target)
        ready = int(code == 0 and not errors and killed == "-" and current != previous and current[1] > 0)
        if ready:
            print(f"EXPORT {target} ({current[1]} bytes)")
        elif current == previous or current[1] <= 0:
            errors.append(f"Missing, empty or unchanged export {target}")
    stats = "RUN elapsed=%.2fs peak_rss=%.2fGiB peak_vram=%.2fGiB free_min=%.2fGiB" % (
        time.time() - t0, peak_rss, peak_vram, min_free)
    with open(log, "a", encoding="utf-8") as lf:
        lf.write("\n" + stats + "\n")
    print(stats)
    for e in errors[:12]:
        print("  ", e)
    print("RESULT exit=%d ready=%d errors=%d killed=%s log=%s" % (code, ready, len(errors), killed, log), flush=True)
    if killed != "-":
        print("Game stopped by the memory or timeout monitor. Close other heavy apps and try again.")
    if not a.log and not target and code == 0 and killed == "-" and not errors:
        return 0
    return 0 if (code == 0 and ready and not errors and killed == "-") else 1


if __name__ == "__main__":
    sys.exit(main())
