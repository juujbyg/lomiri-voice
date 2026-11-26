#!/usr/bin/python3
"""Makes the keyboard's Keyboard.qml with Lomiri Voice's microphone in it.

    make-keyboard.py <original Keyboard.qml> <output> [VoiceBar.qml URL]

Adds one Loader to the suggestion bar (WordRibbon). The Loader shows
VoiceBar.qml from Lomiri Voice's own folder; if that file or its plugin is
missing, the Loader stays empty and the keyboard works as before. If the
original doesn't look exactly as expected, nothing is written and the exit
code is 1, so the stock keyboard stays in use.
"""
import sys

DEFAULT_URL = "file:///userdata/lomiri-voice/qml/LomiriVoice/VoiceBar.qml"
MARK = "// lomiri-voice"

ANCHOR = """                    onHeightChanged: fullScreenItem.reportKeyboardVisibleRect();
                }
                //TODO: Sets the theme for all UITK components used in the OSK."""

LOADER = """                    onHeightChanged: fullScreenItem.reportKeyboardVisibleRect();

                    Loader { %s
                        objectName: "voiceBarLoader"
                        anchors.fill: parent
                        z: 2
                        source: "%s"
                        onLoaded: item.keyboard = fullScreenItem
                    }
                }
                //TODO: Sets the theme for all UITK components used in the OSK."""


def patch(text, url=DEFAULT_URL):
    if MARK in text:
        raise ValueError("already patched")
    if text.count(ANCHOR) != 1:
        raise ValueError("the WordRibbon block isn't as expected")
    if text.count("WordRibbon {") != 1:
        raise ValueError("expected one WordRibbon")
    return text.replace(ANCHOR, LOADER % (MARK, url))


def main():
    if len(sys.argv) not in (3, 4):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    src, dst = sys.argv[1], sys.argv[2]
    url = sys.argv[3] if len(sys.argv) == 4 else DEFAULT_URL
    with open(src, encoding="utf-8", newline="") as f:
        text = f.read()
    try:
        out = patch(text, url)
    except ValueError as e:
        print("Keyboard.qml: %s; left unchanged" % e, file=sys.stderr)
        return 1
    with open(dst, "w", encoding="utf-8", newline="") as f:
        f.write(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
