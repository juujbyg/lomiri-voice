# Lomiri Voice: private voice typing for Ubuntu Touch

A microphone button in the on-screen keyboard. Tap it, speak, and the words
appear in whatever app you're typing in, as you speak. Recognition runs on the
phone with [Vosk](https://alphacephei.com/vosk/); no audio or text leaves the
phone, and no audio is saved.

- Languages: English, Spanish, French, German, Italian, Portuguese, Catalan,
  Dutch (one small model each, 32–50 MB). It follows the keyboard's language.
- Say punctuation in English or Spanish: "comma", "period", "question mark",
  "new line" / "coma", "punto", "signo de interrogación", "punto y aparte".
- It stops by itself after 3.5 s without new words, or when you tap the red
  button. The × cancels the words that aren't final yet.
- The microphone shows only where the keyboard shows word suggestions, so
  never in password, PIN, number or phone fields. If you turned word
  suggestions off (System Settings > Keyboard), turn them back on to see it.

Needs root (SSH or a terminal with sudo), because it adds to the system
keyboard. Tested on a Pixel 3a XL, Ubuntu Touch 24.04-2.x.

## Install

Copy this folder to the phone and run:

    sudo ./lomiri-voice.sh install        # downloads English and Spanish (~80 MB)
    sudo ./lomiri-voice.sh add fr         # more languages
    ./lomiri-voice.sh status
    sudo /userdata/lomiri-voice/lomiri-voice.sh uninstall

The read-only system is never changed. At each start, the keyboard's own
`Keyboard.qml` is copied to `/run`, one Loader is added to its suggestion bar,
and the copy is mounted over the original. If a system update changes that
file in a way the patch doesn't recognise, nothing is mounted and the stock
keyboard stays. If the keyboard reports an error after turning on, it is
turned off again by itself.

## How it works

- `LomiriVoice/VoiceBar.qml`: the button and the bar shown while dictating.
  Words go into the text field as the keyboard's underlined "preedit" text and
  are committed when the engine finalises them.
- `LomiriVoice/libLomiriVoice.so` (`plugin/voicetyping.cpp`): starts the engine
  as a separate process for one dictation and reads its output. A slow or
  crashing engine can't take the keyboard down.
- `engine/voice_engine.py`: Python standard library plus `libvosk.so` through
  ctypes. Records with `parec` (16 kHz mono), recognises while you speak, adds
  spoken punctuation, capitals and spaces, and exits when done. Memory: about
  170 MB, only while dictating.
- Models are downloaded over HTTPS by `models.py` and refused unless their
  size and SHA-256 match `models.json`.

## Why Vosk and not Whisper

Measured on the Pixel 3a (Snapdragon 670), 10.5 s Spanish sentence:

| engine | time after you stop talking | punctuation |
|---|---|---|
| Vosk small-es | under 1 s (it works while you speak; 2.5 s total for 10.5 s of audio) | spoken |
| whisper.cpp tiny | 3.9 s | automatic, but mistakes ("Describo") |
| whisper.cpp base | 8.2 s | automatic |
| whisper.cpp small | 28.8 s | automatic |

## Build

    wsl sh plugin/build.sh                # the QML plugin, in the clickable arm64 image
    python3 -I tests/formatter_test.py    # text formatting
    python3 -I tests/patch_test.py        # the Keyboard.qml patch

Licence: GPL-3.0. Bundled parts are listed in `NOTICE`.
