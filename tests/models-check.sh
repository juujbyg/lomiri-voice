#!/bin/sh
# Loads every installed model in the engine, one at a time, on the phone:
#   sh models-check.sh [folder with <lang>.wav files]
# A language with a <lang>.wav there is fed that recording and its text is shown;
# the others get two seconds of silence, which proves the model loads and the
# engine finishes cleanly. Prints how long each run took (load + recording).
set -u
DIR=${LOMIRI_VOICE_DIR:-/userdata/lomiri-voice}
WAVS=${1:-$(cd "$(dirname "$0")" && pwd)}
T=$(mktemp -d /tmp/voice-models.XXXXXX); trap 'rm -rf "$T"' EXIT
python3 -I -c 'import wave,sys; w=wave.open(sys.argv[1],"wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000); w.writeframes(b"\0"*64000); w.close()' "$T/silence.wav"
fails=0
for m in "$DIR"/models/*/; do
    l=$(basename "$m")
    wav="$WAVS/$l.wav"; [ -f "$wav" ] || wav="$T/silence.wav"
    start=$(date +%s%N)
    # In --wav mode the engine ignores stdin EOF and stops after the recording.
    out=$(VOICE_FAST=1 python3 -I "$DIR/engine/voice_engine.py" --model "$m" --lang "$l" --sentence-start --wav "$wav" </dev/null 2>"$T/err")
    end=$(date +%s%N)
    ready=$(echo "$out" | grep -c '"ready"')
    done_=$(echo "$out" | grep -c '"done"')
    text=$(echo "$out" | python3 -I -c 'import json,sys
print("".join(json.loads(l).get("final","") for l in sys.stdin if l.startswith("{")))')
    ms=$(( (end - start) / 1000000 ))
    if [ "$ready" -ge 1 ] && [ "$done_" -ge 1 ]; then s=ok; else s=FAIL; fails=$((fails + 1)); fi
    printf '%-3s %-4s %3d.%d s  %s\n' "$l" "$s" $((ms / 1000)) $((ms % 1000 / 100)) "${text:-(nothing heard)}"
done
exit $fails
