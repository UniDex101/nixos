# NixOS TTS & Audio Setup Audit & Migration Guide

This document records the exact state of the text-to-speech tools, audio configurations, and manual workarounds applied to this NixOS system. It serves as an authoritative reference for future sessions and as a step-by-step restoration guide on a new system without disk cloning.

**Last major update:** Migrated the SAM backend from the buffer-constrained `samtts` Python library to `modern-sam` (Node.js engine with dynamic phoneme buffers & CMUdict), backed by a stdout-isolated Node helper, full pronunciation dictionary (`dict.sam`), configurable environment variables, and adjusted walkie-talkie DSP defaults.

---

## 1. System Inventory & Hardware Considerations

### Hardware Notes
* **GPU:** AMD Radeon RX 5700 (Discrete)
  * **Architecture:** RDNA 1 (`gfx1010`)
  * **STS / RVC Constraint:** AMD and upstream ROCm PyTorch distributions dropped native support for `gfx1010`. Real-time RVC was intentionally omitted. If voice conversion is used in the future, it runs strictly on CPU or via offline batch inference.

### Declarative Changes in NixOS
Applied to `~/nixos-dots/applications.nix` and copied to `/etc/nixos/applications.nix`:
* **Removed:** `espeak-ng`
* **Added to `environment.systemPackages`:**
  * `nodejs_24` (or latest nodejs runtime for `modern-sam`)
  * `piper-tts` (Fast neural TTS based on ONNX Runtime)
  * `portaudio` (Portable Audio I/O C library)
  * `pipewire`, `wireplumber`, `qpwgraph`
* **Added to `programs.nix-ld.libraries`:**
  * `portaudio` (Crucial for `sounddevice` dynamic library resolution)
  * `alsa-lib`
  * `stdenv.cc.cc.lib` (Provides standard C/C++ runtimes)

### Audio Loopback Routing (`audio.nix`)
PipeWire config defines a virtual loopback device:
* `virtual_mic_sink`: TTS audio input node (`Audio/Sink`).
* `virtual_mic`: Output source selected as microphone in applications (`Audio/Source`).
* *Tip:* To prevent hearing yourself with latency, ensure in `qpwgraph` that `virtual_mic_sink` is not linked to your hardware headphones sink.

---

## 2. Directory Layout & Installed Tools

| Tool / Component | Type | Location / Target | Notes |
| :--- | :--- | :--- | :--- |
| **modern-sam** | TTS Synthesis Engine | `~/.local/share/sam/modern-sam/` | Fork of discordier/sam. No phoneme limits, supports CMUdict. |
| **modern-sam bridge** | Node Helper | `~/.local/share/sam/modern-sam/render.js` | Silences internal debug stdout, pipes raw 22050 Hz WAV bytes to stdout. |
| **sam-cli repo** | Auxiliary CLI / Reference | `~/.local/share/sam/sam-cli/` | Archived reference CLI. |
| **Pronunciation Dict** | Text / Phoneme mapping | `~/.local/share/sam/dict.sam` | Plain text substitutions and `/PHONETIC/` pass-throughs. |
| **Kokoro-82M** | Neural TTS | `~/.local/share/kokoro/` | Houses `kokoro-v1.0.onnx` and `voices-v1.0.bin`. Uses isolated venv. |
| **Piper TTS** | Fast Neural TTS | `~/.local/share/piper/` | Nixpkgs installed. Uses `en_US-lessac-medium.onnx`. |
| **Global Python Venv** | Audio & DSP Runtime | `~/.global/.python3/` | Houses `numpy`, `scipy`, `faster-whisper`, `sounddevice`. |
| **SAM Library** | Core Audio & DSP | `~/sam_lib.py` | Bridges text to `modern-sam`, applies walkie-talkie DSP and volume. |
| **SAM Driver** | CLI Tool | `~/sam.py` | Command line runner (default static intensity: 50%). |
| **SAM Interactive** | Terminal REPL | `~/sam_cli.py` | Interactive shell with runtime `:v` (volume) and `:s` (static) controls. |
| **STT Voice Loop** | Mic-to-SAM Bridge | `~/stt_loop.py` | Real-time `whisper-tiny.en` CPU INT8 speech-to-speech loop. |
| **Fish Functions** | Shell Integration | `~/.config/fish/functions/` | Wrappers for library paths (`sam`, `sami`, `stt`). |

---

## 3. Pronunciation Dictionary (`dict.sam`)

Location: `~/.local/share/sam/dict.sam`

```txt
# Comments start with #
# Format: "original" = "replacement"
# Use /phonemes/ for phonetic mode

"SMP" = "S. M. Pee."
"S.M.Pee" = "S. M. Pee."
"Skibidi toilet" = "/SKIH4BIXDIY TOY4LET/"
"keras" = "KEHR4AXS"
"unstable" = "AHNSTEY4BAXL"
```

- Word-boundary aware, case-insensitive.
- Longest matches evaluate first.
- Text enclosed in `/.../` is directly processed as raw phonetic symbols.

---

## 4. Installed Source Scripts

### 1. Node Bridge: `~/.local/share/sam/modern-sam/render.js`
Must intercept `console.log` to prevent `modern-sam`'s CMUdict debug text from polluting binary WAV data on stdout.

```javascript
#!/usr/bin/env node
const fs = require('fs');
const path = require('path');

// Mute stdout console.log from modern-sam so only raw WAV bytes hit stdout
const realLog = console.log;
console.log = (...args) => {
  // process.stderr.write(args.join(' ') + '\n');
};

const SamJs = require(path.join(__dirname, 'dist', 'samjs.js'));

function getArg(flag, fallback) {
  const idx = process.argv.indexOf(flag);
  return idx !== -1 && process.argv[idx + 1] ? Number(process.argv[idx + 1]) : fallback;
}

const opts = {
  moderncmu: true,
  debug: false,
};

if (process.argv.includes('--pitch'))  opts.pitch  = getArg('--pitch', 64);
if (process.argv.includes('--speed'))  opts.speed  = getArg('--speed', 72);
if (process.argv.includes('--mouth'))  opts.mouth  = getArg('--mouth', 128);
if (process.argv.includes('--throat')) opts.throat = getArg('--throat', 128);

const sam = new SamJs(opts);

function run(rawText) {
  const text = (rawText || '').trim();
  if (!text) process.exit(0);
  try {
    const wav = sam.renderwav(text);
    process.stdout.write(Buffer.from(wav));
  } catch (err) {
    process.stderr.write(`[modern-sam error]: ${err.message}\n`);
    process.exit(1);
  }
}

if (process.argv[2] && !process.argv[2].startsWith('--')) {
  run(process.argv[2]);
} else {
  const stdinBuffer = fs.readFileSync(0, 'utf-8');
  run(stdinBuffer);
}
```

### 2. Python Bridge: `~/sam_lib.py`
```python
#!/usr/bin/env python3
"""Shared SAM TTS + walkie-talkie DSP library powered by modern-sam."""
import os
import sys
import io
import wave
import subprocess
import numpy as np
import re
from scipy.signal import butter, sosfilt
from pathlib import Path

# Paths configurable via environment variables
SAM_DATA_DIR = Path(os.environ.get("SAM_DATA_DIR", Path.home() / ".local/share/sam"))
MODERN_SAM_PATH = Path(
    os.environ.get(
        "MODERN_SAM_PATH",
        SAM_DATA_DIR / "modern-sam" / "render.js"
    )
)
DICT_PATH = Path(os.environ.get("SAM_DICT_PATH", SAM_DATA_DIR / "dict.sam"))


def load_pronunciation_dict(path: Path = DICT_PATH) -> dict[str, str]:
    """Load simple 'key' = 'value' dictionary. Supports # comments."""
    d = {}
    if not path.exists():
        return d
    try:
        for line in path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            m = re.match(r'^["\']?(.+?)["\']?\s*=\s*["\']?(.*?)["\']?\s*$', line)
            if m:
                key, val = m.group(1).strip(), m.group(2).strip()
                d[key] = val
    except Exception as e:
        print(f"[sam] Warning: failed to load dict: {e}")
    return d


_PRON_DICT = load_pronunciation_dict()


def apply_pronunciation_dict(text: str, pron_dict: dict[str, str] = None) -> str:
    if pron_dict is None:
        pron_dict = _PRON_DICT
    for key in sorted(pron_dict.keys(), key=len, reverse=True):
        pattern = r"\b" + re.escape(key) + r"\b"
        text = re.sub(pattern, pron_dict[key], text, flags=re.IGNORECASE)
    return text


def walkie_talkie_dsp(float_audio: np.ndarray, sample_rate: int = 22050, intensity: float = 1.0) -> np.ndarray:
    """intensity: 0.0 = clean, 0.5 = subtle radio, 1.0 = full walkie-talkie grit."""
    if len(float_audio) == 0:
        return float_audio

    n = len(float_audio)
    t = np.arange(n) / sample_rate

    # Bandpass (military radio ~300–3200 Hz)
    sos = butter(4, [300, 3200], btype="bandpass", fs=sample_rate, output="sos")
    filtered = sosfilt(sos, float_audio)

    # Saturation / overdrive
    drive = 2.8 + 0.7 * intensity
    driven = np.tanh(filtered * drive)

    # Base static / hiss
    noise_level = 0.018 * intensity
    noise = np.random.normal(0, noise_level, n)
    active = np.abs(driven) > 0.015
    driven += noise * (0.35 + 0.65 * active)

    # Random pops / cracks
    pop_prob = 0.0004 * intensity
    pop_mask = np.random.random(n) < pop_prob
    if np.any(pop_mask):
        driven[pop_mask] += np.random.normal(0, 0.45 * intensity, np.sum(pop_mask))

    # Amplitude flutter / fading
    flutter = (
        0.72
        + 0.18 * np.sin(2 * np.pi * 1.2 * t)
        + 0.10 * np.sin(2 * np.pi * 0.35 * t + np.cumsum(np.random.normal(0, 0.02, n)))
    )
    flutter = np.clip(flutter * (0.85 + 0.15 * intensity), 0.35, 1.15)
    driven *= flutter

    # Short glitch / dropout bursts
    glitch_prob = 0.00015 * intensity
    glitch_starts = np.where(np.random.random(n) < glitch_prob)[0]
    for start in glitch_starts:
        length = int(np.random.randint(40, 180))  # ~2–8 ms at 22 kHz
        end = min(start + length, n)
        if np.random.random() < 0.6:
            driven[start:end] = np.random.normal(0, 0.35 * intensity, end - start)
        else:
            driven[start:end] *= 0.05

    return np.clip(driven, -1.0, 1.0)


def _call_modern_sam(text: str) -> bytes | None:
    """Invoke the Node helper with text passed over stdin."""
    if not MODERN_SAM_PATH.exists():
        print(f"[sam] Error: Node renderer not found at {MODERN_SAM_PATH}", file=sys.stderr)
        return None

    proc = subprocess.run(
        ["node", str(MODERN_SAM_PATH)],
        input=text.encode("utf-8"),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if proc.returncode != 0:
        err = proc.stderr.decode("utf-8", errors="ignore").strip()
        print(f"[sam] modern-sam error: {err}", file=sys.stderr)
        return None

    return proc.stdout


def render_speech(text: str, volume: int = 35, intensity: float = 0.5) -> bytes | None:
    """Renders text via modern-sam (no phoneme buffer limits) and applies DSP."""
    if not text or not text.strip():
        return None

    text = apply_pronunciation_dict(text)
    raw_wav = _call_modern_sam(text)
    if not raw_wav:
        return None

    try:
        with wave.open(io.BytesIO(raw_wav), "rb") as wf:
            framerate = wf.getframerate()
            sampwidth = wf.getsampwidth()
            frames = wf.readframes(wf.getnframes())

        if sampwidth == 1:
            samples = np.frombuffer(frames, dtype=np.uint8)
            float_audio = (samples.astype(np.float32) - 128.0) / 128.0
        elif sampwidth == 2:
            samples = np.frombuffer(frames, dtype=np.int16)
            float_audio = samples.astype(np.float32) / 32768.0
        else:
            print(f"[sam] Unsupported sample width: {sampwidth}", file=sys.stderr)
            return raw_wav
    except Exception as e:
        print(f"[sam] Failed to parse WAV: {e}", file=sys.stderr)
        return None

    processed = walkie_talkie_dsp(float_audio, sample_rate=framerate, intensity=intensity)

    vol_scale = max(0.0, min(float(volume) / 100.0, 1.5))
    scaled = processed * vol_scale

    out_uint8 = np.clip((scaled * 128.0) + 128.0, 0, 255).astype(np.uint8).tobytes()
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(1)
        wf.setframerate(framerate)
        wf.writeframes(out_uint8)

    return buf.getvalue()


def speak(text: str, volume: int = 35, intensity: float = 0.5) -> None:
    """Render and stream directly into PipeWire via pw-play."""
    wav = render_speech(text, volume=volume, intensity=intensity)
    if wav:
        subprocess.run(["pw-play", "-"], input=wav, check=True)
```

### 3. CLI Driver: `~/sam.py`
Updated with default static intensity of 50 (0.5).

```python
#!/usr/bin/env python3
import sys
import argparse
from sam_lib import speak

def main():
    parser = argparse.ArgumentParser(description="SAM TTS with Walkie-Talkie DSP")
    parser.add_argument("-v", "--volume", type=int, default=35, help="Playback volume percentage (0-100, default: 35)")
    parser.add_argument("-s", "--static", type=int, default=50, help="Static/glitch intensity (0-200, default: 50)")
    parser.add_argument("text", nargs="*", help="Text to speak")
    args = parser.parse_args()

    if args.text:
        text = " ".join(args.text).strip()
    elif not sys.stdin.isatty():
        text = sys.stdin.read().strip()
    else:
        text = ""

    if text:
        speak(text, volume=args.volume, intensity=args.static / 100.0)

if __name__ == "__main__":
    main()
```

### 4. Interactive Console: `~/sam_cli.py`
```python
#!/usr/bin/env python3
import readline
from sam_lib import speak

def main():
    volume = 35
    intensity = 0.5
    exit_commands = {"quit", "q", "exit", "leave", ":q"}
    print("=== SAM Walkie-Talkie Console ===")
    print("Type text to speak.")
    print("Commands: ':v <0-100>' volume, ':s <0-200>' static intensity, 'q' to exit.\n")

    while True:
        try:
            line = input(f"[{volume}% | s{int(intensity*100)}] > ").strip()
            if not line:
                continue
            if line.lower() in exit_commands:
                print("Closing transmission.")
                break
            if line.startswith(":v "):
                parts = line.split()
                if len(parts) == 2 and parts[1].isdigit():
                    volume = int(parts[1])
                    print(f"Volume adjusted to {volume}%")
                continue
            if line.startswith(":s "):
                parts = line.split()
                if len(parts) == 2 and parts[1].isdigit():
                    intensity = max(0.0, min(int(parts[1]) / 100.0, 2.0))
                    print(f"Static intensity adjusted to {int(intensity*100)}")
                continue
            speak(line, volume=volume, intensity=intensity)
        except (KeyboardInterrupt, EOFError):
            print("\nTransmission ended.")
            break

if __name__ == "__main__":
    main()
```

### 5. Speech-To-Speech Loop: `~/stt_loop.py`
```python
#!/usr/bin/env python3
import os
import sys
import numpy as np
import sounddevice as sd
from faster_whisper import WhisperModel
from sam_lib import speak

SAMPLE_RATE = 16000
SILENCE_LIMIT_SEC = 0.8
ENERGY_THRESHOLD = 0.035

print("Loading Whisper STT (tiny.en, CPU INT8)...")
model = WhisperModel("tiny.en", device="cpu", compute_type="int8")

print("\n[*] Listening to default input device. Speak into your mic...")

recording = []
is_speaking = False
silence_frames = 0
chunk_duration = 0.1
chunk_samples = int(SAMPLE_RATE * chunk_duration)
silence_frame_limit = int(SILENCE_LIMIT_SEC / chunk_duration)

with sd.InputStream(samplerate=SAMPLE_RATE, channels=1, dtype="float32") as stream:
    while True:
        data, _ = stream.read(chunk_samples)
        rms = np.sqrt(np.mean(data**2))

        if rms > ENERGY_THRESHOLD:
            if not is_speaking:
                is_speaking = True
                print("[*] Voice detected...", end="\r", flush=True)
            recording.append(data.flatten())
            silence_frames = 0
        elif is_speaking:
            recording.append(data.flatten())
            silence_frames += 1

            if silence_frames > silence_frame_limit:
                audio_np = np.concatenate(recording)
                recording = []
                is_speaking = False

                if len(audio_np) < SAMPLE_RATE * 0.4:
                    continue

                print("\n[+] Transcribing...", end="\r", flush=True)
                segments, _ = model.transcribe(audio_np, beam_size=1, language="en")
                text = " ".join([s.text.strip() for s in segments]).strip()

                if text:
                    print(f"\n[Transcribed]: {text}")
                    speak(text, intensity=0.5)
                else:
                    print("\n[-] No speech recognized.")
```

---

## 5. Shell Integration & NixOS Runtime Setup

Fish wrappers ensure `portaudio` and `gcc-unwrapped` libraries are visible to Python at runtime without global impurity.

### `~/.config/fish/functions/sam.fish`
```fish
function sam
    env LD_LIBRARY_PATH="(nix-build --no-out-link '<nixpkgs>' -A gcc-unwrapped.lib)/lib:$LD_LIBRARY_PATH" ~/.global/.python3/bin/python3 ~/sam.py $argv
end
```

### `~/.config/fish/functions/sami.fish`
```fish
function sami
    env LD_LIBRARY_PATH="(nix-build --no-out-link '<nixpkgs>' -A gcc-unwrapped.lib)/lib:$LD_LIBRARY_PATH" ~/.global/.python3/bin/python3 ~/sam_cli.py $argv
end
```

### `~/.config/fish/functions/stt.fish`
```fish
function stt
    env LD_LIBRARY_PATH="(nix-build --no-out-link '<nixpkgs>' -A portaudio)/lib:(nix-build --no-out-link '<nixpkgs>' -A gcc-unwrapped.lib)/lib:$NIX_LD_LIBRARY_PATH:$LD_LIBRARY_PATH" ~/.global/.python3/bin/python3 ~/stt_loop.py $argv
end
```

---

## 6. Fresh Reinstallation Checklist

1. Clone or copy `~/.local/share/sam/modern-sam` and build dist (`npm run build` or ensure `dist/samjs.js` exists).
2. Place `render.js` in `~/.local/share/sam/modern-sam/` and `chmod +x render.js`.
3. Create `~/.local/share/sam/dict.sam`.
4. Ensure `python3`, `node`, `pipewire`, `wireplumber`, and `portaudio` are in NixOS packages.
5. Create the python venv `~/.global/.python3` and run:
   ```fish
   ~/.global/.python3/bin/pip install numpy scipy sounddevice faster-whisper
   ```
6. Copy `sam_lib.py`, `sam.py`, `sam_cli.py`, and `stt_loop.py` to home and set permissions (`chmod +x ~/*.py`).
7. Install the fish wrapper functions into `~/.config/fish/functions/`.