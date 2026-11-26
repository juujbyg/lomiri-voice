#!/usr/bin/python3
"""Lomiri Voice engine: turns speech from the microphone into text, on the phone.

The keyboard starts one engine per dictation and ends it afterwards. Speech is
recognised by Vosk (Kaldi) with a model stored on the phone; nothing is sent
anywhere and no audio is written to disk. Python standard library only, plus
libvosk through ctypes.

    voice_engine.py --model DIR --lang es [--sentence-start] [--space] [--wav FILE]

Output, one JSON object per line on stdout:
    {"ready": true}                      the model is loaded (audio is kept from the start)
    {"level": 0.42}                      microphone level, 0..1, about 10 times a second
    {"partial": " hola qué tal"}         the current guess, formatted, replaces the last partial
    {"final": " Hola, qué tal."}         text to insert for good
    {"done": true, "heard": true}        the engine has finished
    {"error": "..."}                     followed by exit code 1
Input: a line "stop" (or the end of stdin) stops listening and flushes the last
words. SIGTERM cancels at once.

It stops by itself after STOP_AFTER_PAUSE seconds without new words, after
NOTHING_HEARD seconds if nobody spoke, and after MAX_SECONDS in any case.
--wav reads a 16 kHz mono 16-bit WAV instead of the microphone (for tests).
"""
import argparse
import array
import ctypes
import json
import math
import os
import queue
import signal
import subprocess
import sys
import threading
import time

RATE = 16000
CHUNK = 3200                    # bytes: 100 ms of 16-bit mono audio
STOP_AFTER_PAUSE = 3.5
NOTHING_HEARD = 7.0
MAX_SECONDS = 120.0
HERE = os.path.dirname(os.path.abspath(__file__))

# Spoken punctuation, longest phrases first within each language.
PUNCTUATION = {
    "en": [
        ("new paragraph", "\n\n"), ("new line", "\n"),
        ("question mark", "?"), ("exclamation mark", "!"), ("exclamation point", "!"),
        ("full stop", "."), ("period", "."), ("comma", ","), ("colon", ":"),
        ("semicolon", ";"),
    ],
    "es": [
        ("punto y aparte", ".\n"), ("punto y seguido", "."), ("punto y coma", ";"),
        ("nuevo párrafo", "\n\n"), ("nueva línea", "\n"), ("nueva linea", "\n"),
        ("signo de interrogación", "?"), ("signo de exclamación", "!"),
        ("dos puntos", ":"), ("interrogación", "?"), ("exclamación", "!"),
        ("punto", "."), ("coma", ","),
    ],
    "fr": [
        ("point d'interrogation", "?"), ("point d'exclamation", "!"), ("point virgule", ";"),
        ("nouvelle ligne", "\n"), ("à la ligne", "\n"), ("deux points", ":"),
        ("virgule", ","), ("point", "."),
    ],
    "de": [
        ("neue zeile", "\n"), ("neuer absatz", "\n\n"), ("fragezeichen", "?"),
        ("ausrufezeichen", "!"), ("doppelpunkt", ":"), ("semikolon", ";"),
        ("komma", ","), ("punkt", "."),
    ],
    "it": [
        ("punto interrogativo", "?"), ("punto esclamativo", "!"), ("punto e virgola", ";"),
        ("nuova riga", "\n"), ("a capo", "\n"), ("due punti", ":"),
        ("virgola", ","), ("punto", "."),
    ],
    "pt": [
        ("ponto de interrogação", "?"), ("ponto de exclamação", "!"), ("ponto e vírgula", ";"),
        ("ponto final", "."), ("nova linha", "\n"), ("dois pontos", ":"),
        ("vírgula", ","), ("ponto", "."),
    ],
    "ru": [
        ("вопросительный знак", "?"), ("восклицательный знак", "!"), ("новая строка", "\n"),
        ("точка с запятой", ";"), ("двоеточие", ":"), ("запятая", ","), ("точка", "."),
    ],
}
# Languages written without spaces between words.
NO_SPACES = {"zh", "ja"}
SENTENCE_END = ".!?"
ENGLISH_I = {"i": "I", "i'm": "I'm", "i'll": "I'll", "i've": "I've", "i'd": "I'd"}


class Formatter:
    """Turns Vosk's lowercase words into text: spoken punctuation, capitals,
    spaces, and Spanish opening ¿ ¡. format() returns the text to insert after
    what is already in the field; commit=True keeps its state for the next part."""

    def __init__(self, lang, sentence_start=True, need_space=False):
        self.lang = lang
        self.cap = sentence_start
        self.space = need_space
        self.phrases = [(p.split(), s) for p, s in PUNCTUATION.get(lang, [])]
        self.joiner = "" if lang in NO_SPACES else " "
        if lang in NO_SPACES:
            self.space = False

    def _items(self, words):
        i = 0
        while i < len(words):
            for phrase, sym in self.phrases:
                if words[i:i + len(phrase)] == phrase:
                    yield None, sym
                    i += len(phrase)
                    break
            else:
                yield words[i], None
                i += 1

    def format(self, raw, commit=False):
        cap, space = self.cap, self.space
        out = ""
        start = 0 if cap else None      # where the current sentence starts in out
        for word, sym in self._items(raw.split()):
            if word is not None:
                if space:
                    out += self.joiner
                if self.lang == "en":
                    word = ENGLISH_I.get(word, word)
                if cap:
                    start = len(out)
                    word = word[:1].upper() + word[1:]
                    cap = False
                out += word
                space = True
                continue
            for ch in sym:
                if ch == "\n":
                    out = out.rstrip(" ") + "\n"
                    cap, space, start = True, False, None
                elif ch in SENTENCE_END:
                    if self.lang == "es" and ch in "?!" and start is not None:
                        out = out[:start] + ("¿" if ch == "?" else "¡") + out[start:]
                    out += ch
                    cap, space, start = True, True, None
                else:
                    out += ch
                    space = True
        if self.lang in NO_SPACES:
            space = False
        if commit:
            self.cap, self.space = cap, space
        return out


def load_vosk():
    # libvosk needs libatomic, which the phone doesn't have: load our copy first.
    atomic = os.path.join(HERE, "libatomic.so.1")
    if os.path.exists(atomic):
        ctypes.CDLL(atomic, mode=ctypes.RTLD_GLOBAL)
    lib = ctypes.CDLL(os.path.join(HERE, "libvosk.so"))
    lib.vosk_set_log_level.argtypes = [ctypes.c_int]
    lib.vosk_model_new.restype = ctypes.c_void_p
    lib.vosk_model_new.argtypes = [ctypes.c_char_p]
    lib.vosk_model_free.argtypes = [ctypes.c_void_p]
    lib.vosk_recognizer_new.restype = ctypes.c_void_p
    lib.vosk_recognizer_new.argtypes = [ctypes.c_void_p, ctypes.c_float]
    lib.vosk_recognizer_free.argtypes = [ctypes.c_void_p]
    lib.vosk_recognizer_accept_waveform.restype = ctypes.c_int
    lib.vosk_recognizer_accept_waveform.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
    for name in ("vosk_recognizer_result", "vosk_recognizer_partial_result",
                 "vosk_recognizer_final_result"):
        getattr(lib, name).restype = ctypes.c_char_p
        getattr(lib, name).argtypes = [ctypes.c_void_p]
    lib.vosk_set_log_level(-1)
    return lib


def die_with_parent():
    # If the keyboard goes away, so do we (and parec, which gets the same).
    try:
        libc = ctypes.CDLL(None, use_errno=True)
        libc.prctl(1, signal.SIGTERM)          # PR_SET_PDEATHSIG
    except OSError:
        pass


def level_of(chunk):
    samples = array.array("h", chunk[:len(chunk) - len(chunk) % 2])
    if sys.byteorder != "little":
        samples.byteswap()
    if not samples:
        return 0.0
    rms = math.sqrt(sum(s * s for s in samples[::4]) / len(samples[::4]))
    # About -60 dBFS (quiet room) to -10 dBFS (loud speech) mapped onto 0..1.
    db = 20 * math.log10(max(rms, 1.0) / 32768.0)
    return round(min(1.0, max(0.0, (db + 60) / 50)), 2)


class Source:
    """Audio as 100 ms chunks in a queue; None marks the end."""

    def __init__(self, wav=None):
        self.chunks = queue.Queue()
        self.proc = None
        if wav:
            threading.Thread(target=self._read_wav, args=(wav,), daemon=True).start()
            return
        env = {k: v for k, v in os.environ.items() if k != "PULSE_PROP"}
        self.proc = subprocess.Popen(
            ["parec", "--raw", "--format=s16le", "--rate=%d" % RATE, "--channels=1",
             "--latency-msec=60", "--client-name=Voice typing", "--stream-name=Dictation"],
            stdout=subprocess.PIPE, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            env=env, preexec_fn=die_with_parent)
        threading.Thread(target=self._read_pipe, daemon=True).start()

    def _read_pipe(self):
        f = self.proc.stdout
        while True:
            data = f.read(CHUNK)
            if not data:
                break
            self.chunks.put(data)
        self.chunks.put(None)

    def _read_wav(self, path):
        import wave
        with wave.open(path) as w:
            if (w.getframerate(), w.getnchannels(), w.getsampwidth()) != (RATE, 1, 2):
                emit(error="the WAV must be 16 kHz mono 16-bit")
                os._exit(1)
            fast = os.environ.get("VOICE_FAST") == "1"
            while True:
                data = w.readframes(CHUNK // 2)
                if not data:
                    break
                self.chunks.put(data)
                if not fast:
                    time.sleep(len(data) / (2.0 * RATE))
        # A test file ends in silence, as a speaker would.
        for _ in range(int((STOP_AFTER_PAUSE + 1) * 10)):
            self.chunks.put(b"\0" * CHUNK)
        self.chunks.put(None)

    def stop(self):
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()


_out_lock = threading.Lock()


def emit(**kw):
    with _out_lock:
        sys.stdout.write(json.dumps(kw, ensure_ascii=False) + "\n")
        sys.stdout.flush()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--lang", default="en")
    ap.add_argument("--sentence-start", action="store_true")
    ap.add_argument("--space", action="store_true")
    ap.add_argument("--wav")
    a = ap.parse_args()

    die_with_parent()
    signal.signal(signal.SIGTERM, lambda *_: os._exit(0))
    if not os.path.isdir(a.model):
        emit(error="no voice model for this language")
        return 1

    stop = threading.Event()

    def watch_stdin():
        for line in sys.stdin:
            if line.strip() == "stop":
                stop.set()
                return
        if not a.wav:           # tests may run with no stdin at all
            stop.set()
    threading.Thread(target=watch_stdin, daemon=True).start()

    # Start listening before loading the model, so the first words aren't lost.
    src = Source(a.wav)
    try:
        lib = load_vosk()
    except OSError as e:
        src.stop()
        emit(error="can't load the speech engine: %s" % e)
        return 1
    model = lib.vosk_model_new(a.model.encode())
    if not model:
        src.stop()
        emit(error="can't load the voice model")
        return 1
    rec = lib.vosk_recognizer_new(model, float(RATE))
    emit(ready=True)

    fmt = Formatter(a.lang, a.sentence_start, a.space)
    heard = False
    audio_s = 0.0           # seconds of audio processed
    last_words = 0.0        # audio time when the words last changed
    last_partial = ""
    last_level = 0.0
    stopping = False

    def finish_text(raw):
        nonlocal heard, last_partial
        raw = raw.strip()
        if raw:
            heard = True
            emit(final=fmt.format(raw, commit=True))
        last_partial = ""

    while True:
        if stop.is_set() and not stopping:
            stopping = True
            src.stop()
        try:
            chunk = src.chunks.get(timeout=0.2)
        except queue.Empty:
            if stopping and not src.proc:
                break
            continue
        if chunk is None:
            break
        audio_s += len(chunk) / (2.0 * RATE)
        if audio_s - last_level >= 0.1:
            emit(level=level_of(chunk))
            last_level = audio_s
        if lib.vosk_recognizer_accept_waveform(rec, chunk, len(chunk)):
            text = json.loads(lib.vosk_recognizer_result(rec).decode()).get("text", "")
            if text.strip():
                last_words = audio_s
            finish_text(text)
        else:
            part = json.loads(lib.vosk_recognizer_partial_result(rec).decode()).get("partial", "")
            if part != last_partial:
                last_partial = part
                if part.strip():
                    heard = True
                    last_words = audio_s
                emit(partial=fmt.format(part))
        if not stopping:
            quiet = audio_s - last_words
            if (heard and quiet >= STOP_AFTER_PAUSE) or (not heard and audio_s >= NOTHING_HEARD) \
                    or audio_s >= MAX_SECONDS:
                stopping = True
                src.stop()

    finish_text(json.loads(lib.vosk_recognizer_final_result(rec).decode()).get("text", ""))
    lib.vosk_recognizer_free(rec)
    lib.vosk_model_free(model)
    emit(done=True, heard=heard)
    return 0


if __name__ == "__main__":
    sys.exit(main())
