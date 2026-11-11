#!/usr/bin/env python3
"""Drive production Watch Together code with two bundled libmpv cores and generated video."""
from pathlib import Path
import csv
import statistics
import subprocess
import sys
import tempfile
import shutil

repo = Path(__file__).resolve().parents[2]
measure = sys.argv[1:] == ["--measure"]
if sys.argv[1:] and not measure:
    raise SystemExit("usage: shared-show-session-mpv-smoke.py [--measure]")
with tempfile.TemporaryDirectory(prefix="yina-shared-mpv-") as directory:
    root = Path(directory)
    for episode in ("A", "B"):
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i",
                        f"color=black:size=64x36:rate=24:duration={90 if measure else 30}", "-c:v", "ffv1", "-y",
                        str(root / f"{episode}.mkv")], check=True)
    header = root / "mpv.h"
    header.write_text("#include <mpv/client.h>\n")
    sources = []
    names = ["SharedShowSession.swift", "SharedShowLAN.swift", "SharedShowClock.swift", "SharedShowStore.swift",
             "ShowEpisodeIndexReader.swift", "PlayerState.swift"]
    if (repo / "yina/SharedShowDownloadRequest.swift").exists():
        names.append("SharedShowDownloadRequest.swift")
    for name in names:
        copy = root / name
        shutil.copyfile(repo / "yina" / name, copy)
        if name == "SharedShowSession.swift":
            source = copy.read_text()
            marker = "  var lanReadyForSharedPlayback: Bool {"
            assert source.count(marker) == 1
            source = source.replace(marker, '''  nonisolated(unsafe) static var testCheckpointGate: DispatchSemaphore?
  nonisolated static let testCheckpointEntered = DispatchSemaphore(value: 0)
  var testMeasurementDiagnostic: String {
    "barrier=\\(lanBarrierGeneration);waiting=\\(lanWaitingForReady);local=\\(lanLocalReady);" +
    "peerReady=\\(lanPeerReady.values.allSatisfy { $0 });peers=\\(lanPeerReady.count);" +
    "userPaused=\\(lanUserPaused);playAt=\\(String(describing: lanPlayAtHostTime));" +
    "revision=\\(lanRevision);stateRevision=\\(String(describing: lanState?.revision));" +
    "restart=\\(lanRestartPending);fresh=\\(String(describing: lanFreshReadinessGeneration));" +
    "pendingPause=\\(String(describing: lanPendingLocalPause));" +
    "overridePaused=\\(String(describing: lanCommandOverride?.paused));" +
    "overrideWaiting=\\(String(describing: lanCommandOverride?.waitingForReady))"
  }
''' + marker)
            gate_marker = "    lane.addOperation { [weak self] in"
            assert source.count(gate_marker) >= 1
            source = source.replace(gate_marker, gate_marker + '''
      if let gate = Self.testCheckpointGate {
        Self.testCheckpointEntered.signal()
        gate.wait()
        Self.testCheckpointGate = nil
      }
''', 1)
            copy.write_text(source)
        sources.append(copy)
    binary = root / "session"
    subprocess.run(["xcrun", "swiftc", "-parse-as-library", "-target", "arm64-apple-macos27.0",
                    "-module-cache-path", str(root / "modules"), "-I", str(repo / "deps/include"),
                    "-import-objc-header", str(header),
                    *map(str, [*sources, repo / "other/tests/shared-show-session-mpv-smoke.swift"]),
                    str(repo / "deps/lib/libmpv.2.dylib"), "-Xlinker", "-rpath", "-Xlinker",
                    str(repo / "deps/lib"), "-o", str(binary)], check=True)
    host = subprocess.Popen([str(binary), str(root), "host-measure" if measure else "host"], stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True)
    try:
        ready = root / "test-host-ready"
        import time
        deadline = time.monotonic() + 30
        while not ready.exists() and host.poll() is None and time.monotonic() < deadline:
            time.sleep(0.05)
        if not ready.exists():
            raise RuntimeError("Host did not advertise: " + (host.communicate(timeout=5)[0] or ""))
        if measure:
            time.sleep(10)  # Join a room whose host has already played for ten seconds.
        client = subprocess.run([str(binary), str(root), "client-measure" if measure else "client"],
                                capture_output=True, text=True, timeout=100)
        host_output = host.communicate(timeout=30)[0]
        print(host_output)
        print(client.stdout)
        if host.returncode or client.returncode:
            raise RuntimeError(f"Host exit {host.returncode}; client exit {client.returncode}: {client.stderr}")
        if measure:
            def samples(role):
                with (root / f"{role}-samples.csv").open(newline="") as source:
                    return [{**row, "t": float(row["t"]), "pos": float(row["pos"]),
                             "paused": int(row["paused"]), "cache": int(row["cache"]),
                             "seeking": int(row["seeking"])} for row in csv.DictReader(source)]

            hosts, clients = samples("host"), samples("client")
            assert len(hosts) > 200 and len(clients) > 200, "Missing position samples"

            def interpolated(rows, t):
                for left, right in zip(rows, rows[1:]):
                    if left["t"] <= t <= right["t"]:
                        gap = right["t"] - left["t"]
                        if gap > 0.35 or left["paused"] != right["paused"] or left["seeking"] or right["seeking"]:
                            return None
                        return left["pos"] + (right["pos"] - left["pos"]) * (t - left["t"]) / gap
                return None

            failures = []
            for stage, grace, limit in [("initial_join", 0.75, 0.25), ("guest_resume", 0.75, 0.15),
                                        ("resume_play", 1.0, 0.15),
                                        ("seek_play", 1.0, 0.20), ("buffer_recovery", 1.0, 0.20)]:
                stage_hosts = [row for row in hosts if row["stage"] == stage]
                if not stage_hosts:
                    failures.append(f"{stage}: no host samples")
                    continue
                start = stage_hosts[0]["t"] + grace
                window = [row for row in stage_hosts if row["t"] >= start]
                host_paused = sum(row["paused"] for row in window)
                client_window = [row for row in clients if start <= row["t"] <= stage_hosts[-1]["t"]]
                client_paused = sum(row["paused"] for row in client_window)
                print(f"{stage} engine states: host paused {host_paused}/{len(window)}, "
                      f"guest paused {client_paused}/{len(client_window)}; "
                      f"host position {stage_hosts[0]['pos']:.3f}→{stage_hosts[-1]['pos']:.3f}s")
                if stage in ("guest_resume", "resume_play") and host_paused > max(2, len(window) // 20):
                    failures.append(f"{stage}: host paused for {host_paused}/{len(window)} samples")
                pairs = [(row["t"] - stage_hosts[0]["t"], row["pos"] - peer)
                         for row in stage_hosts if row["t"] >= start and not row["paused"]
                         if (peer := interpolated(clients, row["t"])) is not None]
                if len(pairs) < 5:
                    failures.append(f"{stage}: only {len(pairs)} comparable samples")
                    continue
                magnitudes = sorted(abs(skew) for _, skew in pairs)
                p95 = magnitudes[int(0.95 * (len(magnitudes) - 1))]
                print(f"{stage}: n={len(pairs)} signed skew host-client; "
                      f"first={pairs[0][1]:+.3f}s median={statistics.median(skew for _, skew in pairs):+.3f}s "
                      f"p95_abs={p95:.3f}s max_abs={magnitudes[-1]:.3f}s "
                      f"last={pairs[-1][1]:+.3f}s")
                if stage in ("guest_resume", "resume_play"):
                    print(f"{stage} trajectory (seconds since stage, host-client skew): " +
                          ", ".join(f"{elapsed:.0f}s:{skew:+.3f}s" for elapsed, skew in pairs[::max(1, len(pairs)//12)]))
                if stage == "guest_resume":
                    for label, rows in (("host", hosts), ("client", clients)):
                        changes = []
                        last = None
                        for row in rows:
                            if stage_hosts[0]["t"] <= row["t"] <= stage_hosts[-1]["t"]:
                                diagnostic = ";".join(part for part in row["diagnostic"].split(";")
                                                      if not part.startswith(("revision=", "stateRevision=")))
                                state = (row["paused"], diagnostic)
                                if state != last:
                                    changes.append(f'{row["t"]-stage_hosts[0]["t"]:.2f}s pause={row["paused"]} {diagnostic}')
                                    last = state
                        print(f"{label} guest_resume transitions:\n  " + "\n  ".join(changes[:30]))
                if p95 > limit:
                    failures.append(f"{stage}: p95 absolute skew {p95:.3f}s > {limit:.3f}s")
            if failures:
                raise AssertionError("Position sync failed: " + "; ".join(failures))
    finally:
        if host.poll() is None:
            host.terminate()
            host.wait(timeout=5)
