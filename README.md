# yt-tool

YouTube downloader with a clean web UI. Paste URLs, pick MP3 or MP4, download in bulk.

## Requirements

- [yt-dlp](https://github.com/yt-dlp/yt-dlp) — `brew install yt-dlp`
- [ffmpeg](https://ffmpeg.org/) — `brew install ffmpeg`
- Python 3 (standard library only, no pip installs)

## Quick Start

```bash
python3 yt-app.py
```

Open **http://localhost:7778** in your browser.

- Paste YouTube URLs (one per line)
- Toggle **MP3** or **MP4**
- Hit **Download All**
- MP3s → `~/Music` · MP4s → `~/Downloads`

## CLI Tool (`yt.sh`)

Swiss army knife for YouTube from the terminal:

```bash
# Download audio as MP3
bash yt.sh mp3 https://youtu.be/VIDEO_ID

# Download video as MP4
bash yt.sh mp4 https://youtu.be/VIDEO_ID

# Pull transcript (no download)
bash yt.sh transcript https://youtu.be/VIDEO_ID

# Analyze transcript with an LLM via OpenRouter
bash yt.sh research https://youtu.be/VIDEO_ID "Summarize key insights" output.md

# Show video info
bash yt.sh info https://youtu.be/VIDEO_ID
```

### `research` command

Requires `OPENROUTER_API_KEY` in your environment. Uses `deepseek/deepseek-chat` by default, auto-upgrades to `google/gemini-2.5-flash` for transcripts over 60K words.

```bash
export OPENROUTER_API_KEY=your_key_here
bash yt.sh research https://youtu.be/VIDEO_ID "Extract key insights" notes.md
```

## License

MIT
