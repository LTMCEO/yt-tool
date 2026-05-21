#!/usr/bin/env python3
# yt-app.py — zabrain YouTube Downloader
# python3 yt-app.py  →  localhost:7778

import json, os, subprocess, threading, uuid
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

YT_SH = Path(__file__).parent / "yt.sh"
JOBS = {}  # job_id → {status, lines, cmd}
LOCK = threading.Lock()

HTML = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>zabrain · yt downloader</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600&family=JetBrains+Mono:wght@400;500&display=swap" rel="stylesheet">
<style>
  *, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }
  :root {
    --bg: #0d0d0f;
    --surface: #18181c;
    --border: #2a2a30;
    --accent: #7c6aff;
    --accent-dim: rgba(124,106,255,0.15);
    --text: #e8e8ee;
    --muted: #6b6b7a;
    --green: #22c55e;
    --red: #ef4444;
    --yellow: #f59e0b;
    --mono: 'JetBrains Mono', monospace;
  }
  body { background: var(--bg); color: var(--text); font-family: 'Inter', system-ui, sans-serif; font-size: 14px; min-height: 100vh; }
  header { display: flex; align-items: center; gap: 10px; padding: 18px 28px; border-bottom: 1px solid var(--border); }
  .logo { font-size: 15px; font-weight: 600; letter-spacing: -0.3px; }
  .logo span { color: var(--accent); }
  .sub { color: var(--muted); font-size: 12px; margin-left: auto; font-family: var(--mono); }
  main { max-width: 780px; margin: 40px auto; padding: 0 24px; }
  .card { background: var(--surface); border: 1px solid var(--border); border-radius: 14px; padding: 24px; margin-bottom: 20px; }
  label { display: block; font-size: 12px; font-weight: 500; color: var(--muted); letter-spacing: 0.05em; text-transform: uppercase; margin-bottom: 8px; }
  textarea {
    width: 100%; background: var(--bg); border: 1px solid var(--border); border-radius: 8px;
    color: var(--text); font-family: var(--mono); font-size: 13px; line-height: 1.6;
    padding: 12px 14px; resize: vertical; min-height: 110px; outline: none;
    transition: border-color 0.15s;
  }
  textarea:focus { border-color: var(--accent); }
  textarea::placeholder { color: var(--muted); }
  .toggle-row { display: flex; gap: 10px; margin-top: 18px; }
  .toggle { flex: 1; padding: 11px; border-radius: 9px; border: 1px solid var(--border); background: var(--bg);
    color: var(--muted); font-family: 'Inter', sans-serif; font-size: 13px; font-weight: 500; cursor: pointer; transition: all 0.15s; text-align: center; }
  .toggle.active { background: var(--accent-dim); border-color: var(--accent); color: var(--text); }
  .btn {
    width: 100%; margin-top: 16px; padding: 13px; border-radius: 9px; border: none;
    background: var(--accent); color: #fff; font-family: 'Inter', sans-serif;
    font-size: 14px; font-weight: 600; cursor: pointer; transition: opacity 0.15s;
  }
  .btn:hover { opacity: 0.88; }
  .btn:disabled { opacity: 0.4; cursor: not-allowed; }
  #queue { display: flex; flex-direction: column; gap: 10px; }
  .job { background: var(--surface); border: 1px solid var(--border); border-radius: 12px; overflow: hidden; }
  .job-header { display: flex; align-items: center; gap: 10px; padding: 12px 16px; cursor: pointer; }
  .job-dot { width: 8px; height: 8px; border-radius: 50%; flex-shrink: 0; }
  .dot-running { background: var(--yellow); animation: pulse 1s infinite; }
  .dot-done { background: var(--green); }
  .dot-failed { background: var(--red); }
  @keyframes pulse { 0%,100%{opacity:1} 50%{opacity:0.3} }
  .job-url { font-family: var(--mono); font-size: 12px; color: var(--muted); flex: 1; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .job-type { font-size: 11px; font-weight: 600; color: var(--accent); font-family: var(--mono); flex-shrink: 0; }
  .job-status { font-size: 12px; font-weight: 500; flex-shrink: 0; }
  .status-running { color: var(--yellow); }
  .status-done { color: var(--green); }
  .status-failed { color: var(--red); }
  .job-log { display: none; border-top: 1px solid var(--border); padding: 10px 16px; background: var(--bg);
    font-family: var(--mono); font-size: 11px; color: var(--muted); max-height: 200px; overflow-y: auto; line-height: 1.7; }
  .job-log.open { display: block; }
  .empty { text-align: center; color: var(--muted); padding: 32px; font-size: 13px; }
</style>
</head>
<body>
<header>
  <div class="logo"><span>za</span>brain</div>
  <div style="color:var(--muted);font-size:13px;">yt downloader</div>
  <div class="sub">localhost:7778</div>
</header>
<main>
  <div class="card">
    <label>YouTube URLs — one per line</label>
    <textarea id="urls" placeholder="https://www.youtube.com/watch?v=...&#10;https://youtu.be/...&#10;https://www.youtube.com/watch?v=..."></textarea>
    <div class="toggle-row">
      <button class="toggle active" id="mp3-btn" onclick="setFormat('mp3')">MP3 — Audio only</button>
      <button class="toggle" id="mp4-btn" onclick="setFormat('mp4')">MP4 — Video</button>
    </div>
    <button class="btn" id="dl-btn" onclick="startDownloads()">Download All</button>
  </div>
  <div id="queue"><div class="empty">Paste URLs above and hit Download All</div></div>
</main>
<script>
let fmt = 'mp3';
function setFormat(f) {
  fmt = f;
  document.getElementById('mp3-btn').classList.toggle('active', f === 'mp3');
  document.getElementById('mp4-btn').classList.toggle('active', f === 'mp4');
}

async function startDownloads() {
  const raw = document.getElementById('urls').value.trim();
  if (!raw) return;
  const urls = raw.split('\\n').map(u => u.trim()).filter(u => u.startsWith('http'));
  if (!urls.length) return;

  document.getElementById('dl-btn').disabled = true;
  const q = document.getElementById('queue');
  if (q.querySelector('.empty')) q.innerHTML = '';

  for (const url of urls) {
    const res = await fetch('/start', {
      method: 'POST',
      headers: {'Content-Type':'application/json'},
      body: JSON.stringify({ url, fmt })
    });
    const { job_id } = await res.json();
    addJobCard(job_id, url, fmt);
    pollJob(job_id);
  }

  document.getElementById('urls').value = '';
  document.getElementById('dl-btn').disabled = false;
}

function addJobCard(id, url, type) {
  const q = document.getElementById('queue');
  const div = document.createElement('div');
  div.className = 'job';
  div.id = 'job-' + id;
  div.innerHTML = `
    <div class="job-header" onclick="toggleLog('${id}')">
      <div class="job-dot dot-running" id="dot-${id}"></div>
      <div class="job-url">${url}</div>
      <div class="job-type">${type.toUpperCase()}</div>
      <div class="job-status status-running" id="status-${id}">downloading…</div>
    </div>
    <div class="job-log" id="log-${id}"></div>
  `;
  q.prepend(div);
}

function toggleLog(id) {
  document.getElementById('log-' + id).classList.toggle('open');
}

function pollJob(id) {
  const es = new EventSource('/stream?id=' + id);
  const log = document.getElementById('log-' + id);
  const dot = document.getElementById('dot-' + id);
  const status = document.getElementById('status-' + id);

  es.onmessage = (e) => {
    const d = JSON.parse(e.data);
    if (d.line) {
      log.innerHTML += d.line.replace(/</g,'&lt;') + '\\n';
      log.scrollTop = log.scrollHeight;
    }
    if (d.done) {
      es.close();
      if (d.ok) {
        dot.className = 'job-dot dot-done';
        status.className = 'job-status status-done';
        status.textContent = '✓ done';
      } else {
        dot.className = 'job-dot dot-failed';
        status.className = 'job-status status-failed';
        status.textContent = '✗ failed';
        log.classList.add('open');
      }
    }
  };
  es.onerror = () => {
    es.close();
    dot.className = 'job-dot dot-failed';
    status.className = 'job-status status-failed';
    status.textContent = '✗ error';
  };
}
</script>
</body>
</html>"""


def run_job(job_id, url, fmt):
    out_dir = str(Path.home() / ("Music" if fmt == "mp3" else "Downloads"))
    cmd = ["bash", str(YT_SH), fmt, url, out_dir]
    with LOCK:
        JOBS[job_id]["cmd"] = " ".join(cmd)

    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    for line in proc.stdout:
        line = line.rstrip()
        with LOCK:
            JOBS[job_id]["lines"].append(line)
    proc.wait()
    with LOCK:
        JOBS[job_id]["done"] = True
        JOBS[job_id]["ok"] = proc.returncode == 0


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def do_GET(self):
        if self.path == "/":
            self._html(HTML)
        elif self.path.startswith("/stream"):
            job_id = self.path.split("id=")[-1]
            self._stream(job_id)
        else:
            self._404()

    def do_POST(self):
        if self.path == "/start":
            length = int(self.headers.get("Content-Length", 0))
            body = json.loads(self.rfile.read(length))
            job_id = str(uuid.uuid4())[:8]
            with LOCK:
                JOBS[job_id] = {"lines": [], "done": False, "ok": False}
            t = threading.Thread(target=run_job, args=(job_id, body["url"], body["fmt"]), daemon=True)
            t.start()
            self._json({"job_id": job_id})
        else:
            self._404()

    def _stream(self, job_id):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("X-Accel-Buffering", "no")
        self.end_headers()

        sent = 0
        import time
        while True:
            with LOCK:
                job = JOBS.get(job_id)
                if not job:
                    break
                lines = job["lines"][sent:]
                done = job["done"]
                ok = job["ok"]

            for line in lines:
                payload = json.dumps({"line": line})
                try:
                    self.wfile.write(f"data: {payload}\n\n".encode())
                    self.wfile.flush()
                except Exception:
                    return
            sent += len(lines)

            if done and not lines:
                payload = json.dumps({"done": True, "ok": ok})
                try:
                    self.wfile.write(f"data: {payload}\n\n".encode())
                    self.wfile.flush()
                except Exception:
                    pass
                break
            time.sleep(0.2)

    def _html(self, body):
        b = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", len(b))
        self.end_headers()
        self.wfile.write(b)

    def _json(self, data):
        b = json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", len(b))
        self.end_headers()
        self.wfile.write(b)

    def _404(self):
        self.send_response(404)
        self.end_headers()


if __name__ == "__main__":
    port = 7778
    server = HTTPServer(("localhost", port), Handler)
    print(f"zabrain yt downloader → http://localhost:{port}")
    print(f"MP3s → ~/Music    MP4s → ~/Downloads")
    print("Ctrl+C to stop\n")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nstopped.")
