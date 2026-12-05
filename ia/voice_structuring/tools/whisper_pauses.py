"""Transcribes a WAV with the app's own Whisper library and shows the pauses the model would see.

    python3 tools/whisper_pauses.py note.wav \
        --lib ../../client/build/linux/x64/debug/bundle/lib/libwhisper_ggml.so \
        --model /data/cephal-ml/models/ggml-base-q5_1.bin \
        [--vad /data/cephal-ml/models/ggml-silero-v5.1.2.bin]

Calls `request()` of libwhisper_ggml.so with the request `WhisperTranscriber` sends (language auto, 4 threads,
non-speech tokens suppressed, timestamps on), then prints for every segment boundary:
  - the gap between Whisper's timestamps (what `Transcript.paragraphs` uses today);
  - the silence measured in the WAV around that boundary (RMS energy, frames of 20 ms).
and the transcript with `[pause X.Ys]` markers, as FORMAT.md describes it, from either source.

Everything stays on the machine: nothing is sent anywhere.
"""

import argparse
import array
import ctypes
import json
import math
import os
import wave

FRAME = 0.02  # seconds per energy frame


def transcribe(lib_path, model, audio, vad=None, threads=4, prompt=None, keep=False):
    lib = ctypes.CDLL(lib_path)
    lib.request.argtypes = [ctypes.c_char_p]
    lib.request.restype = ctypes.c_char_p
    body = {
        "@type": "getTextFromWavFile", "audio": audio, "model": model, "is_translate": False,
        "threads": threads, "is_verbose": False, "language": "auto", "is_special_tokens": False,
        "is_no_timestamps": False, "n_processors": 1, "split_on_word": False, "no_fallback": False,
        "is_realtime": False, "diarize": False, "speed_up": False, "no_context": False,
        "suppress_non_speech_tokens": True, "keep_model_loaded": keep,
    }
    if prompt:
        body["initial_prompt"] = prompt
    if vad:
        body["vad_model"] = vad
    result = json.loads(lib.request(json.dumps(body).encode()).decode())
    if result.get("@type") == "error":
        raise SystemExit(result.get("message"))
    return result


def energy(path):
    """RMS per 20 ms frame, and a silence threshold from the quietest frames."""
    with wave.open(path) as w:
        assert w.getsampwidth() == 2 and w.getnchannels() == 1, "16-bit mono expected"
        rate = w.getframerate()
        samples = array.array("h", w.readframes(w.getnframes()))
    step = int(rate * FRAME)
    rms = [math.sqrt(sum(s * s for s in samples[i:i + step]) / max(1, len(samples[i:i + step])))
           for i in range(0, len(samples), step)]
    ordered = sorted(rms)
    floor = ordered[len(ordered) // 10]
    loud = ordered[int(len(ordered) * 0.9)]
    return rms, max(floor * 3, floor + 0.1 * (loud - floor))


def silence_around(rms, threshold, t, window=1.0):
    """The longest run of silent frames within `window` s of time t."""
    lo, hi = max(0, int((t - window) / FRAME)), min(len(rms), int((t + window) / FRAME) + 1)
    best = run = 0
    for v in rms[lo:hi]:
        run = run + 1 if v < threshold else 0
        best = max(best, run)
    return best * FRAME


def speech_chunks(rms, threshold, minimum=0.8, shortest=0.3):
    """(start, end) in seconds of the speech between silences of at least `minimum` s."""
    chunks, start, quiet = [], None, 0
    for i, v in enumerate(rms + [0.0] * int(minimum / FRAME + 1)):
        if v >= threshold:
            if start is None:
                start = i
            quiet = 0
        elif start is not None:
            quiet += 1
            if quiet * FRAME >= minimum:
                end = i - quiet + 1
                if (end - start) * FRAME >= shortest:
                    chunks.append((start * FRAME, end * FRAME))
                start, quiet = None, 0
    return chunks


def transcribe_chunked(args, rms, threshold, pad=0.2):
    """Whisper on each stretch of speech, the previous text as prompt: the pauses are the silences cut."""
    with wave.open(args.wav) as w:
        rate = w.getframerate()
        samples = array.array("h", w.readframes(w.getnframes()))
    chunks = speech_chunks(rms, threshold, args.min_pause)
    texts = []
    tmp = os.path.join(args.tmp, "chunk.wav")
    for start, end in chunks:
        lo, hi = max(0, int((start - pad) * rate)), min(len(samples), int((end + pad) * rate))
        with wave.open(tmp, "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(rate)
            out.writeframes(samples[lo:hi].tobytes())
        result = transcribe(args.lib, args.model, tmp, None, args.threads,
                            prompt=" ".join(texts)[-200:] or None, keep=True)
        texts.append(result.get("text", "").strip())
    os.remove(tmp)
    return chunks, texts


def with_pauses(segments, gaps, minimum=0.8):
    parts = []
    for i, seg in enumerate(segments):
        parts.append(seg["text"].strip())
        if i < len(gaps) and gaps[i] >= minimum:
            parts.append(f"[pause {gaps[i]:.1f}s]")
    return " ".join(parts)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("wav")
    parser.add_argument("--lib", required=True)
    parser.add_argument("--model", required=True)
    parser.add_argument("--vad")
    parser.add_argument("--threads", type=int, default=min(4, os.cpu_count() or 1))
    parser.add_argument("--chunked", action="store_true",
                        help="cut the audio at its silences and transcribe each stretch of speech")
    parser.add_argument("--min-pause", type=float, default=0.8)
    parser.add_argument("--tmp", default=os.path.dirname(os.path.abspath(__file__)))
    args = parser.parse_args()

    if args.chunked:
        rms, threshold = energy(args.wav)
        chunks, texts = transcribe_chunked(args, rms, threshold)
        gaps = [chunks[i + 1][0] - chunks[i][1] for i in range(len(chunks) - 1)]
        print(f"{len(chunks)} stretches of speech\n")
        for (start, end), text in zip(chunks, texts):
            print(f"{start:6.2f} → {end:6.2f}  {text}")
        print("\nTranscript:\n  " + with_pauses([{"text": t} for t in texts], gaps, args.min_pause))
        return

    result = transcribe(args.lib, args.model, os.path.abspath(args.wav), args.vad, args.threads)
    segments = result.get("segments", [])
    rms, threshold = energy(args.wav)
    print(f"{len(segments)} segments, VAD {'on' if args.vad else 'off'}\n")
    ts_gaps, wav_gaps = [], []
    for i, seg in enumerate(segments):
        start, end = seg["from_ts"] / 100, seg["to_ts"] / 100
        print(f"{start:6.2f} → {end:6.2f}  {seg['text'].strip()}")
        if i + 1 < len(segments):
            gap = segments[i + 1]["from_ts"] / 100 - end
            silent = silence_around(rms, threshold, end)
            ts_gaps.append(gap)
            wav_gaps.append(silent)
            print(f"          gap {gap:+.2f} s (timestamps), silence {silent:.2f} s (WAV)")
    print("\nWith timestamp gaps:\n  " + with_pauses(segments, ts_gaps))
    print("\nWith WAV silences:\n  " + with_pauses(segments, wav_gaps))


if __name__ == "__main__":
    main()
