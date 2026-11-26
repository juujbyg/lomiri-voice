// Lomiri Voice: the microphone button in the keyboard's suggestion bar, and the
// bar shown while dictating. Loaded by a Loader that make-keyboard.py adds to
// the keyboard's WordRibbon; if anything here fails, only that Loader is empty
// and the keyboard works as before.
//
// Words appear in the text field, underlined, as they are recognised, and are
// committed when the engine finalises them. They go straight to the app through
// maliit (VoiceTyping.showText/commitText), not through the keyboard's word
// engine, whose predictor crashes the keyboard on long multi-word text.
import QtQuick 2.4
import Lomiri.Components 1.3
import LomiriVoice 1.0

Item {
    id: bar

    property var keyboard: null                       // the keyboard's fullScreenItem
    readonly property var theme: keyboard ? keyboard.theme : null
    readonly property string language: maliit_input_method.activeLanguage
    readonly property string lang2: language.substring(0, 2).toLowerCase()
    // Free text and web address/search fields only, never password fields.
    readonly property bool fieldOk: maliit_input_method.contentType === 0 || maliit_input_method.contentType === 4
    property bool hidden: true          // a password field; asked again whenever the field may have changed
    readonly property bool usable: fieldOk && !hidden && VoiceTyping.supports(language)
    // Keyboard.qml shows the suggestion bar for this even where suggestions are off
    // (for the edit buttons, and the microphone where the language has a model).
    readonly property bool wantsRibbon: fieldOk && !hidden
    // Word suggestions on screen right now; the edit buttons use the bar when there are none.
    Repeater { id: suggestions; model: maliit_wordribbon; delegate: Item {} }
    readonly property bool barFree: suggestions.count === 0
    function checkField() {
        hidden = VoiceTyping.hiddenField(maliit_input_method)
        console.log("lomiri-voice: field type " + maliit_input_method.contentType + (hidden ? " (hidden text)" : "")
                    + ", suggestions " + (maliit_word_engine.enabled ? "on" : "off"))
    }
    Component.onCompleted: checkField()
    Connections {
        target: maliit_input_method
        onContentTypeChanged: bar.checkField()
        onKeyboardReset: bar.checkField()
    }
    Connections {
        target: maliit_word_engine
        onEnabledChanged: bar.checkField()
    }
    readonly property bool active: VoiceTyping.state !== "idle"
    property string message: ""

    readonly property var strings: ({
        "en": { listening: "Listening…", starting: "Starting…", stopping: "Finishing…",
                nothing: "Didn't catch anything", failed: "Voice typing failed: ", copied: "Copied", cut: "Cut" },
        "es": { listening: "Escuchando…", starting: "Preparando…", stopping: "Terminando…",
                nothing: "No he oído nada", failed: "Error del dictado: ", copied: "Copiado", cut: "Cortado" },
        "fr": { listening: "J'écoute…", starting: "Démarrage…", stopping: "Je termine…",
                nothing: "Rien entendu", failed: "Échec de la dictée : ", copied: "Copié", cut: "Coupé" },
        "de": { listening: "Ich höre zu…", starting: "Starte…", stopping: "Beende…",
                nothing: "Nichts gehört", failed: "Diktat fehlgeschlagen: ", copied: "Kopiert", cut: "Ausgeschnitten" },
        "it": { listening: "Ascolto…", starting: "Avvio…", stopping: "Termino…",
                nothing: "Non ho sentito nulla", failed: "Dettatura non riuscita: ", copied: "Copiato", cut: "Tagliato" },
        "pt": { listening: "A ouvir…", starting: "A iniciar…", stopping: "A terminar…",
                nothing: "Não ouvi nada", failed: "O ditado falhou: ", copied: "Copiado", cut: "Cortado" },
        "ca": { listening: "Escoltant…", starting: "Preparant…", stopping: "Acabant…",
                nothing: "No he sentit res", failed: "Error del dictat: ", copied: "Copiat", cut: "Retallat" },
        "nl": { listening: "Luisteren…", starting: "Starten…", stopping: "Afronden…",
                nothing: "Niets gehoord", failed: "Dicteren mislukt: ", copied: "Gekopieerd", cut: "Geknipt" },
        "ru": { listening: "Слушаю…", starting: "Запуск…", stopping: "Завершаю…",
                nothing: "Ничего не услышал", failed: "Ошибка диктовки: ", copied: "Скопировано", cut: "Вырезано" }
    })
    function tr(key) { return (strings[lang2] || strings["en"])[key] }

    function begin() {
        message = ""
        // Keep whatever word was half typed, then start after it.
        maliit_event_handler.onKeyReleased("", "commit")
        var left = maliit_input_method.surroundingLeft || ""
        var sentenceStart = /(^\s*|[.!?]\s*|\n\s*)$/.test(left)
        var needSpace = left.length > 0 && !/\s$/.test(left)
        if (keyboard) keyboard.keyFeedback()
        console.log("lomiri-voice: listening (" + lang2 + ")")
        VoiceTyping.start(language, sentenceStart, needSpace)
    }

    property bool showing: false        // our underlined text is in the field

    function clearPreedit() {
        if (showing) VoiceTyping.showText(maliit_input_method, "")
        showing = false
    }

    Connections {
        target: VoiceTyping
        onPartial: {
            VoiceTyping.showText(maliit_input_method, text)
            bar.showing = text !== ""
        }
        onFinal: {
            if (!VoiceTyping.commitText(maliit_input_method, text))
                console.log("lomiri-voice: can't reach the text field")
            bar.showing = false
        }
        onFinished: {
            console.log("lomiri-voice: finished, heard " + heard)
            bar.clearPreedit()
            if (!heard && bar.message === "") bar.message = bar.tr("nothing")
        }
        onFailed: {
            console.log("lomiri-voice: failed: " + message)
            bar.message = bar.tr("failed") + message
        }
    }

    // Stop listening when the keyboard closes, the field changes type or the
    // language is switched.
    Connections {
        target: maliit_geometry
        onShownChanged: {
            if (!maliit_geometry.shown) { VoiceTyping.cancel(); return }
            bar.checkField()
            reportTimer.restart()
            editReportTimer.restart()
            snapIdle.restart()
        }
    }
    onUsableChanged: if (!usable) VoiceTyping.cancel()
    onLanguageChanged: VoiceTyping.cancel()
    onVisibleChanged: if (!visible) VoiceTyping.cancel()
    Component.onDestruction: VoiceTyping.cancel()

    // Tests only (LOMIRI_VOICE_SNAPSHOT set for the keyboard): save what the
    // keyboard shows, since screen capture doesn't include it.
    function snapshot(name) {
        if (VoiceTyping.snapshotDir === "" || !keyboard) return
        keyboard.grabToImage(function (r) { r.saveToFile(VoiceTyping.snapshotDir + "/" + name + ".png") })
    }
    Timer { id: snapIdle; interval: 800; onTriggered: bar.snapshot("idle") }
    Timer { id: snapListening; interval: 2500; onTriggered: bar.snapshot("listening") }
    Timer { id: snapTyping; interval: 800; onTriggered: bar.snapshot("typing") }
    onBarFreeChanged: if (!barFree && VoiceTyping.snapshotDir !== "") snapTyping.restart()
    Connections {
        target: VoiceTyping
        onStateChanged: if (VoiceTyping.state === "listening") snapListening.restart()
    }
    Connections {
        target: micButton
        onVisibleChanged: if (micButton.visible) snapIdle.restart()
    }

    onMessageChanged: if (message !== "") messageTimer.restart()
    Timer { id: messageTimer; interval: bar.message.length < 16 ? 1200 : 2500; onTriggered: bar.message = "" }

    // Edit buttons in the empty bar (no suggestions showing). They use the
    // keyboard's own key sequences, the same ones as its cursor-mode toolbar.
    readonly property var editActions: [
        { icon: "edit-select-all", run: function () { keyboard.selectAll() } },
        { icon: "edit-cut", run: function () { keyboard.cut(); bar.message = bar.tr("cut") } },
        { icon: "edit-copy", run: function () { keyboard.copy(); bar.message = bar.tr("copied") } },
        { icon: "edit-paste", run: function () { keyboard.paste() } },
        { icon: "undo", run: function () { keyboard.undo() } }
    ]
    Row {
        id: editRow
        objectName: "voiceEditButtons"
        visible: bar.wantsRibbon && bar.barFree && !bar.active && bar.message === "" && bar.keyboard !== null
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom
                  right: micButton.visible ? micButton.left : parent.right }
        Repeater {
            id: editButtons
            model: bar.editActions.length
            delegate: Rectangle {
                width: editRow.width / bar.editActions.length
                height: editRow.height
                color: editArea.pressed && bar.theme ? bar.theme.charKeyPressedColor : "transparent"
                Icon {
                    anchors.centerIn: parent
                    width: units.gu(2.4); height: width
                    name: bar.editActions[index].icon
                    color: bar.theme ? bar.theme.fontColor : "black"
                }
                MouseArea {
                    id: editArea
                    anchors.fill: parent
                    onClicked: {
                        if (bar.keyboard) bar.keyboard.keyFeedback()
                        bar.editActions[index].run()
                    }
                }
            }
        }
        // For tests: where the buttons are (select all, cut, copy, paste, undo).
        function report() {
            if (!visible || height <= 0 || editButtons.count === 0) return
            var xs = []
            for (var i = 0; i < editButtons.count; i++) {
                var it = editButtons.itemAt(i)
                xs.push(Math.round(it.mapToItem(null, it.width / 2, 0).x))
            }
            var y = Math.round(mapToItem(null, 0, height / 2).y)
            console.log("lomiri-voice: edit buttons at y " + y + " x " + xs.join(","))
        }
        onVisibleChanged: editReportTimer.restart()
        onWidthChanged: editReportTimer.restart()
        Timer { id: editReportTimer; interval: 700; onTriggered: editRow.report() }
    }

    // Idle: the microphone button at the right end of the suggestions.
    Rectangle {
        id: micButton
        objectName: "voiceMicButton"
        visible: bar.usable && !bar.active && bar.message === ""
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: units.gu(6)
        color: micArea.pressed && bar.theme ? bar.theme.charKeyPressedColor
                                             : (bar.theme ? bar.theme.backgroundColor : "white")
        Rectangle {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            width: units.dp(1); height: parent.height * 0.6
            color: bar.theme ? bar.theme.dividerColor : "grey"
        }
        Icon {
            anchors.centerIn: parent
            width: units.gu(2.6); height: width
            name: "audio-input-microphone-symbolic"
            color: bar.theme ? bar.theme.fontColor : "black"
        }
        MouseArea { id: micArea; anchors.fill: parent; onClicked: bar.begin() }
        // For tests: where the button is on screen (never any typed or dictated text).
        function report() {
            if (!visible || height <= 0) return
            var p = mapToItem(null, width / 2, height / 2)
            console.log("lomiri-voice: microphone at " + Math.round(p.x) + "," + Math.round(p.y))
        }
        onVisibleChanged: reportTimer.restart()
        Timer { id: reportTimer; interval: 600; onTriggered: micButton.report() }
    }

    // Dictating, or a short message afterwards: covers the suggestions.
    Rectangle {
        objectName: "voiceListeningBar"
        visible: bar.active || bar.message !== ""
        anchors.fill: parent
        color: bar.theme ? bar.theme.backgroundColor : "white"

        MouseArea {              // tap anywhere to stop
            anchors.fill: parent
            onClicked: if (bar.active) VoiceTyping.stop(); else bar.message = ""
        }

        Item {
            id: cancelButton
            visible: bar.active
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            width: units.gu(6)
            Icon {
                anchors.centerIn: parent
                width: units.gu(2.2); height: width
                name: "close"
                color: bar.theme ? bar.theme.fontColor : "black"
            }
            MouseArea { anchors.fill: parent; onClicked: VoiceTyping.cancel() }
        }

        Label {
            anchors { left: cancelButton.right; right: stopButton.left; verticalCenter: parent.verticalCenter }
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: bar.theme ? bar.theme.fontColor : "black"
            textSize: Label.Small
            text: bar.message !== "" ? bar.message
                : VoiceTyping.state === "listening" ? bar.tr("listening")
                : VoiceTyping.state === "stopping" ? bar.tr("stopping") : bar.tr("starting")
        }

        Item {
            id: stopButton
            visible: bar.active
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: units.gu(6)
            Rectangle {          // grows with the voice
                anchors.centerIn: parent
                width: units.gu(3.2) * (1 + 0.5 * VoiceTyping.level); height: width
                radius: width / 2
                color: "#e53935"
                opacity: 0.25
                Behavior on width { NumberAnimation { duration: 90 } }
            }
            Rectangle {
                anchors.centerIn: parent
                width: units.gu(3.2); height: width; radius: width / 2
                color: VoiceTyping.state === "listening" ? "#e53935" : "#9e9e9e"
                Icon {
                    anchors.centerIn: parent
                    width: units.gu(1.8); height: width
                    name: "audio-input-microphone-symbolic"
                    color: "white"
                }
            }
            MouseArea { anchors.fill: parent; onClicked: VoiceTyping.stop() }
        }
    }
}
