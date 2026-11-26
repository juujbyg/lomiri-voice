"""Tests make-keyboard.py against the phone's stock Keyboard.qml (python3 -I tests/patch_test.py)."""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("mk", os.path.join(HERE, "..", "make-keyboard.py"))
mk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mk)

with open(os.path.join(HERE, "stock", "Keyboard.qml"), encoding="utf-8", newline="") as f:
    stock = f.read()
fails = 0


def check(cond, what):
    global fails
    if not cond:
        fails += 1
        print("FAIL", what)


out = mk.patch(stock)
check(out.count("Loader {") == 1 and mk.MARK in out, "one Loader added")
check(out.count(mk.DEFAULT_URL) == 1, "VoiceBar URL present")
check(out.replace(mk.LOADER % (mk.MARK, mk.DEFAULT_URL), mk.ANCHOR).replace(mk.RIBBON_NEW % mk.MARK, mk.RIBBON) == stock, "nothing else changed")
check("voiceBarLoader.item.wantsRibbon" in out, "suggestion bar follows the microphone")
check(out.count("{") - out.count("}") == stock.count("{") - stock.count("}"), "braces balanced")
for bad, what in [(out, "already patched"),
                  (stock.replace("WordRibbon {", "WordRibbonX {"), "changed WordRibbon"),
                  (stock.replace("onHeightChanged: fullScreenItem.reportKeyboardVisibleRect();\n                }\n                //TODO",
                                 "onHeightChanged: {}\n                }\n                //TODO"), "changed anchor")]:
    try:
        mk.patch(bad)
        check(False, "refuses: " + what)
    except ValueError:
        pass

print("patch: %d failed" % fails if fails else "patch: all passed")
sys.exit(1 if fails else 0)
