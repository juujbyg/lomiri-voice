// A plain app with one focused text field, for e2e-test.sh. Logs the field's
// text whenever it changes, and the keyboard's rectangle once it shows.
import QtQuick 2.12
import Lomiri.Components 1.3

MainView {
    width: units.gu(45); height: units.gu(80)
    property string seed: ""
    Component.onCompleted: {
        var x = new XMLHttpRequest()
        x.open("GET", "seed", false)
        try { x.send(); seed = x.responseText } catch (e) {}
        console.log("READY visible=" + Qt.inputMethod.visible)
    }

    Page {
        anchors.fill: parent
        header: PageHeader { title: "Voice typing test" }
        TextField {          // seed "#password": a password field instead
            visible: seed === "#password"
            echoMode: TextInput.Password
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: units.gu(2); topMargin: units.gu(8) }
            height: units.gu(20)
            onVisibleChanged: if (visible) forceActiveFocus()
            onTextChanged: console.log("FIELD (password) " + text.length + " characters")
        }
        TextArea {
            id: field
            visible: seed !== "#password"
            objectName: "field"
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: units.gu(2); topMargin: units.gu(8) }
            height: units.gu(20)
            text: seed === "#password" ? "" : seed
            Component.onCompleted: { cursorPosition = text.length; forceActiveFocus() }
            onTextChanged: console.log("FIELD " + JSON.stringify(text))
        }
    }
    Connections {
        target: Qt.inputMethod
        onVisibleChanged: console.log("IM visible " + Qt.inputMethod.visible)
        onKeyboardRectangleChanged: {
            var r = Qt.inputMethod.keyboardRectangle
            console.log("KB " + Math.round(r.x) + " " + Math.round(r.y) + " " + Math.round(r.width) + " " + Math.round(r.height))
        }
    }
    Timer { interval: 60000; running: true; onTriggered: Qt.quit() }
}
