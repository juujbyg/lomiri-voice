"""Tests for the engine's text formatting (runs anywhere: python3 -I tests/formatter_test.py)."""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("voice_engine", os.path.join(HERE, "..", "engine", "voice_engine.py"))
ve = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ve)
F = ve.Formatter

fails = 0


def check(got, want, what):
    global fails
    if got != want:
        fails += 1
        print("FAIL %s\n  got  %r\n  want %r" % (what, got, want))


check(F("es", True, False).format("hola qué tal coma te escribo punto"),
      "Hola qué tal, te escribo.", "es basic")
check(F("es", True, False).format("cómo estás signo de interrogación vale"),
      "¿Cómo estás? Vale", "es question gets ¿")
check(F("es", False, True).format("y tú interrogación"),
      " y tú?", "es mid-sentence: no ¿ (sentence started earlier), leading space")
check(F("en", True, False).format("i think i'm late period new line see you"),
      "I think I'm late.\nSee you", "en I, period, new line")
check(F("en", False, False).format("comma and then"), ", and then", "leading punctuation sticks to the text before")
check(F("en", True, False).format(""), "", "empty")
check(F("fr", True, True).format("bonjour tout le monde"), " Bonjour tout le monde", "language without punctuation words")
check(F("es", True, False).format("punto y aparte"), ".\n", "es punto y aparte")
check(F("es", True, False).format("qué bien exclamación"), "¡Qué bien!", "es exclamation")

check(F("fr", True, False).format("bonjour virgule ça va point d'interrogation"), "Bonjour, ça va?", "fr punctuation")
check(F("de", True, False).format("hallo komma wie geht es fragezeichen"), "Hallo, wie geht es?", "de punctuation")
check(F("pt", True, False).format("olá vírgula tudo bem ponto de interrogação"), "Olá, tudo bem?", "pt punctuation")
check(F("ru", True, False).format("привет запятая как дела вопросительный знак"), "Привет, как дела?", "ru punctuation")
check(F("zh", True, True).format("你好 世界"), "你好世界", "zh: no spaces, even after earlier text")
check(F("ja", True, False).format("こんにちは 世界"), "こんにちは世界", "ja: no spaces")

# Commit keeps the state between parts; partials don't.
f = F("en", True, False)
check(f.format("hello there"), "Hello there", "partial")
check(f.format("hello there period", commit=True), "Hello there.", "first final")
check(f.format("how are you question mark", commit=True), " How are you?", "second final continues the sentence state")
check(f.format("fine", commit=True), " Fine", "after ? a capital")
f = F("es", True, False)
f.format("hola", commit=True)
check(f.format("qué tal interrogación", commit=True), " qué tal?", "es: the ¿ can't go back into an earlier part")

# Level meter
check(ve.level_of(b"\0" * 3200), 0.0, "silence level")
import array, math
loud = array.array("h", [int(16000 * math.sin(i / 3)) for i in range(1600)]).tobytes()
check(ve.level_of(loud) > 0.7, True, "loud level")

print("formatter: %d failed" % fails if fails else "formatter: all passed")
sys.exit(1 if fails else 0)
