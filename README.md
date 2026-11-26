# Lomiri Voice: private voice typing for Ubuntu Touch

A microphone button in the on-screen keyboard. Tap it, speak, and the words
appear in whatever app you're typing in, as you speak. Recognition runs on the
phone with [Vosk](https://alphacephei.com/vosk/); no audio or text leaves the
phone, and no audio is saved.

- 19 languages, one small model each (31–143 MB): English, Spanish, French,
  German, Italian, Portuguese, Catalan, Dutch, Russian, Polish, Czech, Turkish,
  Ukrainian, Arabic, Persian, Japanese, Korean, Chinese and Georgian. It follows
  the keyboard's language. All 19 together take 2.2 GB unpacked.
- Say punctuation in English, Spanish, French, German, Italian, Portuguese and
  Russian: "comma", "period", "question mark", "new line" / "coma", "punto",
  "signo de interrogación", "punto y aparte" / "virgule", "point
  d'interrogation" / "Komma", "Fragezeichen"…
- The models write lowercase; only sentence starts and English "I" get a
  capital, so German nouns stay lowercase. Chinese and Japanese get no spaces.
- It stops by itself after 3.5 s without new words, or when you tap the red
  button. The × cancels the words that aren't final yet.
- The microphone shows in text, search and address fields, also where word suggestions are off, and
  never in password, PIN, number or phone fields (password fields are
  recognised by their hidden-text flag).
- Edit buttons: when the suggestion bar has no suggestions, it shows Select
  all, Cut, Copy, Paste and Undo (the keyboard's own key sequences, the same as
  its cursor-mode toolbar). Typing brings the suggestions back in their place.

| Ready: edit buttons and the microphone | Dictating |
|---|---|
| ![The keyboard with Select all, Cut, Copy, Paste, Undo and a microphone in its suggestion bar](docs/keyboard.png) | ![The suggestion bar while listening: cancel, "Listening…", and a red microphone](docs/listening.png) |

Needs root (SSH or a terminal with sudo), because it adds to the system
keyboard. Tested on a Pixel 3a XL, Ubuntu Touch 24.04-2.x.

## Install

You need Ubuntu Touch 24.04 (tested on 24.04-2.x), the Terminal app (it comes
with the phone) and a passcode, because `sudo` asks for it. If you have none,
set one in System Settings > Security & Privacy > Lock security.

Open the Terminal app and type these lines, one at a time:

    cd ~
    wget https://github.com/juujbyg/lomiri-voice/releases/download/v0.1.0/lomiri-voice-0.1.0.tar.gz
    sha256sum lomiri-voice-0.1.0.tar.gz
    tar xf lomiri-voice-0.1.0.tar.gz && cd lomiri-voice-0.1.0
    sudo ./lomiri-voice.sh install

`sha256sum` prints a long code: it must match the one on the release page,
which proves the download wasn't changed. `install` downloads English and
Spanish (about 80 MB) and turns the keyboard microphone on. Open any app with
a text field to try it.

Other languages (the keyboard needs the same language, in System Settings >
Keyboard): `sudo /userdata/lomiri-voice/lomiri-voice.sh add fr`. The codes
are ar ca cs de en es fa fr it ja ka ko nl pl pt ru tr uk zh.

    /userdata/lomiri-voice/lomiri-voice.sh status          # what's installed
    sudo /userdata/lomiri-voice/lomiri-voice.sh off        # stock keyboard until the next restart
    sudo /userdata/lomiri-voice/lomiri-voice.sh remove fr  # drop a language
    sudo /userdata/lomiri-voice/lomiri-voice.sh uninstall  # remove everything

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

On the phone (root, unlocked): `tests/run-all.sh` dictates through the real
keyboard (virtual microphone, real microphone, cancel, closing, password
fields, edit buttons, French), and `tests/models-check.sh` loads every
installed model.

Licence: GPL-3.0. Bundled parts are listed in `NOTICE`.
