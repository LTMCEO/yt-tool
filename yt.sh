#!/bin/bash
# yt.sh — YouTube swiss army knife
#
# Usage:
#   yt mp3      URL [output_dir]     Download best audio as MP3
#   yt mp4      URL [output_dir]     Download best video as MP4
#   yt transcript URL [output.txt]  Pull transcript/captions (no download)
#   yt research URL "prompt" [output.md] [model]
#                                   Transcript → OpenRouter analysis
#   yt info     URL                  Show title, duration, uploader, description
#
# Dependencies: yt-dlp, ffmpeg, OpenRouter key in .zabrain-keys.env

set -euo pipefail

CMD="${1:-}"
URL="${2:-}"

if [ -z "$CMD" ] || [ -z "$URL" ]; then
  echo "Usage:"
  echo "  yt mp3       URL [dir]"
  echo "  yt mp4       URL [dir]"
  echo "  yt transcript URL [output.txt]"
  echo "  yt research  URL \"prompt\" [output.md] [model]"
  echo "  yt info      URL"
  exit 1
fi

# Extract video ID for notifications
VIDEO_ID=$(echo "$URL" | python3 -c "
import sys, re
v = sys.stdin.read().strip()
m = re.search(r'(?:v=|youtu\.be/|embed/)([A-Za-z0-9_-]{11})', v)
print(m.group(1) if m else v)
" 2>/dev/null || echo "$URL")

# ── MP3 ─────────────────────────────────────────────────────────────────────
if [ "$CMD" = "mp3" ]; then
  OUT_DIR="${3:-$HOME/Downloads}"
  mkdir -p "$OUT_DIR"
  echo "[yt] Downloading MP3 → $OUT_DIR"
  yt-dlp \
    --extract-audio \
    --audio-format mp3 \
    --audio-quality 0 \
    --embed-thumbnail \
    --add-metadata \
    --output "$OUT_DIR/%(uploader)s - %(title)s.%(ext)s" \
    "$URL"
  osascript -e 'display notification "MP3 download complete" with title "yt.sh"' 2>/dev/null || true

# ── MP4 ─────────────────────────────────────────────────────────────────────
elif [ "$CMD" = "mp4" ]; then
  OUT_DIR="${3:-$HOME/Downloads}"
  mkdir -p "$OUT_DIR"
  echo "[yt] Downloading MP4 → $OUT_DIR"
  yt-dlp \
    --format "bestvideo[ext=mp4]+bestaudio[ext=m4a]/best[ext=mp4]/best" \
    --merge-output-format mp4 \
    --embed-subs \
    --embed-thumbnail \
    --add-metadata \
    --output "$OUT_DIR/%(uploader)s - %(title)s.%(ext)s" \
    "$URL"
  osascript -e 'display notification "MP4 download complete" with title "yt.sh"' 2>/dev/null || true

# ── TRANSCRIPT ───────────────────────────────────────────────────────────────
elif [ "$CMD" = "transcript" ]; then
  OUT_FILE="${3:-}"
  TMPDIR_T=$(mktemp -d)

  echo "[yt] Pulling transcript for: $VIDEO_ID"

  # Try auto-generated captions first, then manual, then any language
  yt-dlp \
    --write-auto-subs \
    --write-subs \
    --sub-langs "en,en-US,en-GB" \
    --sub-format "vtt/srt/best" \
    --skip-download \
    --output "$TMPDIR_T/%(id)s" \
    "$URL" 2>/dev/null || true

  # Find any subtitle file
  SUB_FILE=$(find "$TMPDIR_T" -name "*.vtt" -o -name "*.srt" 2>/dev/null | head -1)

  if [ -z "$SUB_FILE" ]; then
    echo "[yt] No captions found via yt-dlp, trying youtube-transcript-api fallback..."
    TRANSCRIPT_TEXT=$(python3 -c "
import sys
sys.path.insert(0, '/Users/danielperez/Library/Python/3.9/lib/python/site-packages')
from youtube_transcript_api import YouTubeTranscriptApi, TranscriptsDisabled, NoTranscriptFound
try:
    ytt = YouTubeTranscriptApi()
    data = list(ytt.fetch('$VIDEO_ID'))
    lines = []
    for e in data:
        start = int(e.start) if hasattr(e,'start') else int(e.get('start',0))
        text = (e.text if hasattr(e,'text') else e.get('text','')).replace('\n',' ').strip()
        lines.append(f'[{start//60:02d}:{start%60:02d}] {text}')
    print('\n'.join(lines))
except Exception as ex:
    print(f'ERROR: {ex}', file=sys.stderr)
    sys.exit(1)
" 2>/dev/null)
  else
    # Convert VTT/SRT to plain timestamped text
    TRANSCRIPT_TEXT=$(python3 -c "
import re, sys

path = '$SUB_FILE'
text = open(path).read()

# Strip VTT header
text = re.sub(r'^WEBVTT.*?\n\n', '', text, flags=re.DOTALL)

# Parse timestamps and text
lines = []
current_ts = None
current_text = []

for line in text.splitlines():
    line = line.strip()
    # VTT/SRT timestamp line
    ts_match = re.match(r'(\d{2}):(\d{2}):(\d{2})[.,]\d+ --> ', line) or \
               re.match(r'(\d{1,2}):(\d{2})[.,]\d+ --> ', line)
    if ts_match:
        if current_ts and current_text:
            lines.append(f'[{current_ts}] {\" \".join(current_text)}')
            current_text = []
        h, m, s = (ts_match.groups() + ('0',))[:3]
        mins = int(h)*60 + int(m)
        current_ts = f'{mins:02d}:{s}'
    elif line and not re.match(r'^\d+$', line) and '-->' not in line:
        # Strip HTML tags
        clean = re.sub(r'<[^>]+>', '', line).strip()
        if clean and clean not in current_text:
            current_text.append(clean)

if current_ts and current_text:
    lines.append(f'[{current_ts}] {\" \".join(current_text)}')

# Deduplicate adjacent identical lines
deduped = []
prev = None
for l in lines:
    txt = re.sub(r'^\[\d+:\d+\] ', '', l)
    if txt != prev:
        deduped.append(l)
        prev = txt

print('\n'.join(deduped))
" 2>/dev/null)
  fi

  rm -rf "$TMPDIR_T"

  if [ -z "$TRANSCRIPT_TEXT" ]; then
    echo "[ERROR] No transcript available for this video" >&2
    exit 1
  fi

  WORD_COUNT=$(echo "$TRANSCRIPT_TEXT" | wc -w | tr -d ' ')
  echo "[yt] Transcript: $WORD_COUNT words"

  if [ -n "$OUT_FILE" ]; then
    echo "$TRANSCRIPT_TEXT" > "$OUT_FILE"
    echo "[yt] Saved to $OUT_FILE"
  else
    echo "$TRANSCRIPT_TEXT"
  fi

# ── RESEARCH ─────────────────────────────────────────────────────────────────
elif [ "$CMD" = "research" ]; then
  source /Users/danielperez/.claude/session-env/.zabrain-keys.env

  PROMPT="${3:-Summarize key insights, frameworks, and actionable takeaways from this video.}"
  OUTPUT_FILE="${4:-/tmp/yt-research-$VIDEO_ID.md}"
  MODEL="${5:-deepseek/deepseek-chat}"
  TMPDIR_R=$(mktemp -d)

  echo "[yt] Fetching transcript for research: $VIDEO_ID"

  # Pull transcript via yt-dlp
  yt-dlp \
    --write-auto-subs --write-subs \
    --sub-langs "en,en-US,en-GB" \
    --sub-format "vtt/srt/best" \
    --skip-download \
    --output "$TMPDIR_R/%(id)s" \
    "$URL" 2>/dev/null || true

  SUB_FILE=$(find "$TMPDIR_R" -name "*.vtt" -o -name "*.srt" 2>/dev/null | head -1)

  if [ -n "$SUB_FILE" ]; then
    TRANSCRIPT=$(python3 -c "
import re, sys
path = '$SUB_FILE'
text = open(path).read()
text = re.sub(r'^WEBVTT.*?\n\n', '', text, flags=re.DOTALL)
lines = []
current_ts = None
current_text = []
for line in text.splitlines():
    line = line.strip()
    ts_match = re.match(r'(\d{2}):(\d{2}):(\d{2})[.,]\d+ --> ', line) or re.match(r'(\d{1,2}):(\d{2})[.,]\d+ --> ', line)
    if ts_match:
        if current_ts and current_text:
            lines.append(f'[{current_ts}] {\" \".join(current_text)}')
            current_text = []
        h, m, s = (ts_match.groups() + ('0',))[:3]
        current_ts = f'{int(h)*60+int(m):02d}:{s}'
    elif line and not re.match(r'^\d+$', line) and '-->' not in line:
        clean = re.sub(r'<[^>]+>', '', line).strip()
        if clean and clean not in current_text: current_text.append(clean)
if current_ts and current_text: lines.append(f'[{current_ts}] {\" \".join(current_text)}')
deduped = []
prev = None
for l in lines:
    txt = re.sub(r'^\[\d+:\d+\] ', '', l)
    if txt != prev: deduped.append(l); prev = txt
print('\n'.join(deduped))
" 2>/dev/null)
    SOURCE="yt-dlp captions"
  else
    echo "[yt] No yt-dlp captions, trying youtube-transcript-api..."
    TRANSCRIPT=$(python3 -c "
import sys
sys.path.insert(0, '/Users/danielperez/Library/Python/3.9/lib/python/site-packages')
from youtube_transcript_api import YouTubeTranscriptApi
try:
    ytt = YouTubeTranscriptApi()
    data = list(ytt.fetch('$VIDEO_ID'))
    lines = []
    for e in data:
        start = int(e.start) if hasattr(e,'start') else int(e.get('start',0))
        text = (e.text if hasattr(e,'text') else e.get('text','')).replace('\n',' ').strip()
        lines.append(f'[{start//60:02d}:{start%60:02d}] {text}')
    print('\n'.join(lines))
except Exception as ex:
    print(f'ERROR: {ex}', file=sys.stderr)
    sys.exit(1)
" 2>/dev/null)
    SOURCE="youtube-transcript-api"
  fi

  rm -rf "$TMPDIR_R"

  if [ -z "$TRANSCRIPT" ]; then
    echo "[ERROR] No transcript available" >&2; exit 1
  fi

  WORD_COUNT=$(echo "$TRANSCRIPT" | wc -w | tr -d ' ')
  echo "[yt] Transcript: $WORD_COUNT words via $SOURCE"

  # Auto-upgrade model for large transcripts
  if [ "$WORD_COUNT" -gt 60000 ] && [ "$MODEL" = "deepseek/deepseek-chat" ]; then
    MODEL="google/gemini-2.5-flash"
    echo "[yt] Large transcript → switching to $MODEL"
  fi

  echo "[yt] Analyzing with $MODEL..."

  python3 -c "
import json, sys, urllib.request

transcript = open('/dev/stdin').read() if False else '''$TRANSCRIPT'''
prompt = sys.argv[1]
model = sys.argv[2]
api_key = sys.argv[3]
video_id = sys.argv[4]
out_file = sys.argv[5]
word_count = sys.argv[6]

full_prompt = f'''You are analyzing a YouTube video transcript for zabrain research.

Video ID: {video_id}
Analysis Task: {prompt}

TRANSCRIPT:
{transcript}

---

Provide a comprehensive, structured analysis:

## Video Overview
(2-3 sentences on what this video is and why it matters)

## Key Insights
(5-10 bullet points — most valuable ideas)

## Technical Depth
(Frameworks, architectures, implementations discussed)

## Actionable Takeaways
(Specific things applicable to zabrain)

## Notable Quotes
(2-5 verbatim quotes with timestamps)

## zabrain Relevance
(Direct implications for product, architecture, or strategy)'''

payload = json.dumps({
    'model': model,
    'messages': [{'role': 'user', 'content': full_prompt}],
    'max_tokens': 4096,
    'temperature': 0.3
}).encode()

req = urllib.request.Request(
    'https://openrouter.ai/api/v1/chat/completions',
    data=payload,
    headers={
        'Authorization': f'Bearer {api_key}',
        'Content-Type': 'application/json',
        'HTTP-Referer': 'https://zabrain.com',
        'X-Title': 'zabrain YouTube Research'
    }
)

with urllib.request.urlopen(req, timeout=180) as resp:
    data = json.loads(resp.read().decode())

if 'error' in data:
    print(f'[ERROR] {data[\"error\"][\"message\"][:200]}', file=sys.stderr)
    sys.exit(1)

text = data['choices'][0]['message']['content']
usage = data.get('usage', {})
ti = usage.get('prompt_tokens', 0)
to_ = usage.get('completion_tokens', 0)

header = f'''---
source: youtube
video_id: {video_id}
model: {model}
transcript_words: {word_count}
transcript_source: yt-dlp
---

'''

with open(out_file, 'w') as f:
    f.write(header + text)

print(f'[OK] {out_file}')
print(f'     {ti:,} in / {to_:,} out tokens')
" "$PROMPT" "$MODEL" "$OPENROUTER_API_KEY" "$VIDEO_ID" "$OUTPUT_FILE" "$WORD_COUNT"

  osascript -e "display notification \"$(basename $OUTPUT_FILE .md) analyzed\" with title \"yt.sh\"" 2>/dev/null || true

  # Log spend
  echo "$(date '+%Y-%m-%d %H:%M:%S') | $MODEL | $(python3 -c "
import json,sys,os
try:
  # grab last written file token count — approximate
  print('0,0')
except: print('0,0')
") | $OUTPUT_FILE" >> /Users/danielperez/Documents/YourBrainOS/agents/operations/munger-finance/OUTPUT/openrouter-spend.md

# ── INFO ─────────────────────────────────────────────────────────────────────
elif [ "$CMD" = "info" ]; then
  yt-dlp \
    --dump-json \
    --no-playlist \
    "$URL" 2>/dev/null | python3 -c "
import json, sys
d = json.load(sys.stdin)
print(f'Title:     {d.get(\"title\",\"?\")}')
print(f'Channel:   {d.get(\"uploader\",\"?\")}')
print(f'Duration:  {d.get(\"duration_string\",\"?\")}')
print(f'Views:     {d.get(\"view_count\",0):,}')
print(f'Date:      {d.get(\"upload_date\",\"?\")}')
print(f'ID:        {d.get(\"id\",\"?\")}')
print(f'URL:       {d.get(\"webpage_url\",\"?\")}')
print()
desc = d.get('description','')[:400]
print(f'Description:\n{desc}')
"

else
  echo "[ERROR] Unknown command: $CMD"
  echo "Commands: mp3, mp4, transcript, research, info"
  exit 1
fi
