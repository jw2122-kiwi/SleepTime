import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets as DCommon

// Material You 3 style time picker, adapted from the DankTimeInput plugin.
// Presented as a modal Popup for the Sleep Time settings page.
//
// Usage:
//   TimePickerDial {
//       is12Hour: root.is12Hour
//       onTimePicked: (hour24, minute) => { ... }
//   }
//   picker.openWith(21, 0)
Popup {
    id: root

    property bool is12Hour: false
    property int draftHour24: 21
    property int draftMinute: 0

    signal timePicked(int hour24, int minute)

    // Dial geometry / animation state
    readonly property real dialSize: Theme.spacingXL * 11
    property real dialAngle: -90
    property bool animateDial: true
    property int dialRevision: 0
    property bool inputError: false
    property string typedBuffer: ""
    property string editMode: "hour"

    width: root.dialSize + Theme.spacingXL * 3
    height: dialColumn.implicitHeight + padding * 2
    padding: Theme.spacingL
    modal: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    parent: Overlay.overlay
    anchors.centerIn: parent

    // The card sits one tone below the dial disc (surfaceContainerHigh) so the
    // picker reads against it, and the hairline keeps it defined on dark themes.
    background: Rectangle {
        color: Theme.surfaceContainer
        radius: Theme.cornerRadiusL
        border.width: Theme.layerOutlineWidth
        border.color: Theme.outlineMedium
    }

    Overlay.modal: Rectangle {
        color: Theme.withAlpha(Theme.scrimColor, Theme.scrimAlpha)
    }

    onOpened: {
        root.typedBuffer = "";
        root.editMode = "hour";
        root.updateDialAngle();
        Qt.callLater(dialRoot.forceActiveFocus);
    }

    Behavior on dialAngle {
        enabled: root.animateDial
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    function openWith(hour24, minute) {
        root.draftHour24 = hour24;
        root.draftMinute = minute;
        root.open();
    }

    function toDisplay(h24) {
        return ((h24 + 11) % 12) + 1;
    }

    function to24(displayHour, isPM) {
        if (isPM) return displayHour === 12 ? 12 : displayHour + 12;
        return displayHour === 12 ? 0 : displayHour;
    }

    function setDraft(h, m) {
        root.draftHour24 = h;
        root.draftMinute = m;
        root.typedBuffer = "";
        root.updateDialAngle();
        root.bumpDial();
    }

    function targetAngle() {
        if (root.editMode === "hour")
            return -90 + (root.draftHour24 % 12) * 30;
        return -90 + root.draftMinute * 6;
    }

    function updateDialAngle() {
        const target = targetAngle();
        let cur = root.dialAngle % 360;
        if (cur < 0) cur += 360;
        const delta = ((target - cur + 540) % 360) - 180;
        root.dialAngle = root.dialAngle + delta;
    }

    function bumpDial() {
        root.dialRevision++;
    }

    function stepTime(dir) {
        if (root.editMode === "hour") {
            setDraft((root.draftHour24 + dir + 24) % 24, root.draftMinute);
        } else {
            setDraft(root.draftHour24, (root.draftMinute + dir * 5 + 60) % 60);
        }
    }

    function selectAt(x, y) {
        const cx = root.dialSize / 2;
        const cy = root.dialSize / 2;
        const dx = x - cx;
        const dy = y - cy;
        const dist = Math.sqrt(dx * dx + dy * dy);
        let deg = Math.atan2(dx, -dy) * 180 / Math.PI;
        if (deg < 0) deg += 360;

        if (root.editMode === "hour") {
            const idx = Math.round(deg / 30) % 12;
            if (root.is12Hour) {
                const h = idx === 0 ? 12 : idx;
                setDraft(to24(h, root.draftHour24 >= 12), root.draftMinute);
            } else {
                const inner = dist < (root.dialSize / 2 - Theme.spacingM) * 0.58;
                setDraft(inner ? idx + 12 : idx, root.draftMinute);
            }
        } else {
            setDraft(root.draftHour24, (Math.round(deg / 30) % 12) * 5);
        }
    }

    function applyHour(v) {
        if (root.is12Hour)
            setDraft(to24(v === 0 ? 12 : v, root.draftHour24 >= 12), root.draftMinute);
        else
            setDraft(v, root.draftMinute);
    }

    function applyMinute(v) {
        setDraft(root.draftHour24, v);
    }

    function commitPartial() {
        if (root.typedBuffer.length === 0)
            return;
        const v = parseInt(root.typedBuffer, 10);
        if (root.editMode === "hour")
            applyHour(v);
        else
            applyMinute(v);
        root.typedBuffer = "";
    }

    function typedDigit(d) {
        if (root.editMode === "hour") {
            if (root.typedBuffer.length === 0) {
                root.typedBuffer = d;
                return;
            }
            const v = parseInt(root.typedBuffer + d, 10);
            const limit = root.is12Hour ? 12 : 23;
            if (v <= limit) {
                applyHour(v);
                root.editMode = "minute";
            } else {
                applyHour(parseInt(root.typedBuffer, 10));
                root.editMode = "minute";
                root.typedBuffer = d;
            }
        } else {
            if (root.typedBuffer.length === 0) {
                root.typedBuffer = d;
                return;
            }
            const v = parseInt(root.typedBuffer + d, 10);
            if (v <= 59) {
                applyMinute(v);
            } else {
                applyMinute(parseInt(root.typedBuffer, 10));
                root.typedBuffer = d;
            }
        }
        root.updateDialAngle();
        root.bumpDial();
    }

    function typedBackspace() {
        if (root.typedBuffer.length > 0) {
            root.typedBuffer = root.typedBuffer.slice(0, -1);
            return;
        }
        if (root.editMode === "minute")
            root.editMode = "hour";
    }

    function typedColon() {
        if (root.typedBuffer.length === 0)
            return false;
        commitPartial();
        if (root.editMode === "hour")
            root.editMode = "minute";
        return true;
    }

    function commitPartialAndToggle() {
        commitPartial();
        root.editMode = root.editMode === "hour" ? "minute" : "hour";
        root.updateDialAngle();
        root.bumpDial();
    }

    function confirmTime() {
        commitPartial();
        root.timePicked(root.draftHour24, root.draftMinute);
        root.close();
    }

    function cancelTime() {
        root.typedBuffer = "";
        root.inputError = false;
        root.close();
    }

    function parseTypedTime(raw) {
        const s = (raw || "").trim().toUpperCase();
        if (!s) return null;
        let m = s.match(/^(\d{1,2})\s*:\s*(\d{2})(?:\s*(AM|PM))?$/);
        if (m) {
            let h = parseInt(m[1], 10);
            const min = parseInt(m[2], 10);
            if (min > 59) return null;
            if (m[3]) {
                if (h < 1 || h > 12) return null;
                h = to24(h, m[3] === "PM");
            } else if (h > 23) {
                return null;
            }
            return { full: true, h: h, m: min };
        }
        m = s.match(/^(\d{1,2})$/);
        if (m) {
            const v = parseInt(m[1], 10);
            if (root.editMode === "hour") {
                if (v > (root.is12Hour ? 12 : 23)) return null;
            } else if (v > 59) {
                return null;
            }
            return { full: false, v: v };
        }
        return null;
    }

    function applyTypedTime() {
        const result = parseTypedTime(centerInput.text);
        if (!result) {
            root.inputError = true;
            errorFlashTimer.restart();
            return false;
        }
        if (result.full)
            setDraft(result.h, result.m);
        else if (root.editMode === "hour")
            applyHour(result.v);
        else
            applyMinute(result.v);
        centerInput.focus = false;
        return true;
    }

    Timer {
        id: errorFlashTimer
        interval: 700
        onTriggered: root.inputError = false
    }

    Column {
        id: dialColumn
        width: parent.width
        spacing: Theme.spacingM

        // ---- Header ----
        StyledText {
            text: I18n.trFor("sleepTime", root.editMode === "hour" ? "Select hour" : "Select minutes")
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.Medium
            color: Theme.surfaceText
            anchors.horizontalCenter: parent.horizontalCenter
        }

        // ---- Time segments ----
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.spacingXS

            StyledRect {
                id: hourSegment
                width: Theme.iconSizeLarge * 2 + Theme.spacingXS
                height: Theme.iconSizeLarge + Theme.spacingXL
                radius: Theme.cornerRadius
                color: root.editMode === "hour" ? Theme.primary : Theme.surfaceContainerHigh
                Behavior on color {
                    ColorAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
                transformOrigin: Item.Center
                scale: root.editMode === "hour" ? 1.06 : 1.0
                Behavior on scale {
                    SpringAnimation { spring: 2.0; damping: 0.5 }
                }

                StyledText {
                    anchors.centerIn: parent
                    text: root.is12Hour
                        ? String(root.toDisplay(root.draftHour24))
                        : String(root.draftHour24).padStart(2, "0")
                    font.pixelSize: Theme.fontSizeLarge
                    font.weight: Font.Bold
                    color: root.editMode === "hour" ? Theme.primaryText : Theme.surfaceText
                    Behavior on color {
                        ColorAnimation { duration: 180 }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        dialRoot.forceActiveFocus();
                        root.commitPartial();
                        root.editMode = "hour";
                        root.updateDialAngle();
                        root.bumpDial();
                    }
                }
            }

            StyledText {
                text: ":"
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Font.Bold
                color: Theme.surfaceVariantText
                anchors.verticalCenter: parent.verticalCenter
            }

            StyledRect {
                id: minuteSegment
                width: Theme.iconSizeLarge * 2 + Theme.spacingXS
                height: Theme.iconSizeLarge + Theme.spacingXL
                radius: Theme.cornerRadius
                color: root.editMode === "minute" ? Theme.primary : Theme.surfaceContainerHigh
                Behavior on color {
                    ColorAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
                transformOrigin: Item.Center
                scale: root.editMode === "minute" ? 1.06 : 1.0
                Behavior on scale {
                    SpringAnimation { spring: 2.0; damping: 0.5 }
                }

                StyledText {
                    anchors.centerIn: parent
                    text: String(root.draftMinute).padStart(2, "0")
                    font.pixelSize: Theme.fontSizeLarge
                    font.weight: Font.Bold
                    color: root.editMode === "minute" ? Theme.primaryText : Theme.surfaceText
                    Behavior on color {
                        ColorAnimation { duration: 180 }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        dialRoot.forceActiveFocus();
                        root.commitPartial();
                        root.editMode = "minute";
                        root.updateDialAngle();
                        root.bumpDial();
                    }
                }
            }

            Item {
                width: Theme.spacingM
                height: 1
                visible: root.is12Hour
            }

            StyledRect {
                id: amSegment
                visible: root.is12Hour
                width: Theme.iconSizeLarge + Theme.spacingM
                height: Theme.iconSizeLarge + Theme.spacingXL
                radius: Theme.cornerRadius
                color: root.draftHour24 < 12 ? Theme.primary : Theme.surfaceContainerHigh
                Behavior on color {
                    ColorAnimation { duration: 180; easing.type: Easing.OutCubic }
                }

                StyledText {
                    anchors.centerIn: parent
                    text: "AM"
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.Bold
                    color: root.draftHour24 < 12 ? Theme.primaryText : Theme.surfaceText
                    Behavior on color {
                        ColorAnimation { duration: 180 }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        dialRoot.forceActiveFocus();
                        root.commitPartial();
                        if (root.draftHour24 >= 12) setDraft(root.draftHour24 - 12, root.draftMinute);
                    }
                }
            }

            StyledRect {
                id: pmSegment
                visible: root.is12Hour
                width: Theme.iconSizeLarge + Theme.spacingM
                height: Theme.iconSizeLarge + Theme.spacingXL
                radius: Theme.cornerRadius
                color: root.draftHour24 >= 12 ? Theme.primary : Theme.surfaceContainerHigh
                Behavior on color {
                    ColorAnimation { duration: 180; easing.type: Easing.OutCubic }
                }

                StyledText {
                    anchors.centerIn: parent
                    text: "PM"
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.Bold
                    color: root.draftHour24 >= 12 ? Theme.primaryText : Theme.surfaceText
                    Behavior on color {
                        ColorAnimation { duration: 180 }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        dialRoot.forceActiveFocus();
                        root.commitPartial();
                        if (root.draftHour24 < 12) setDraft(root.draftHour24 + 12, root.draftMinute);
                    }
                }
            }
        }

        // ---- Radial dial ----
        Item {
            id: dialRoot
            width: root.dialSize
            height: root.dialSize
            anchors.horizontalCenter: parent.horizontalCenter
            focus: true

            Keys.onPressed: (event) => {
                const key = event.key;
                if (key >= Qt.Key_0 && key <= Qt.Key_9) {
                    root.typedDigit(event.text);
                    event.accepted = true;
                } else if (key === Qt.Key_Backspace || key === Qt.Key_Delete) {
                    root.typedBackspace();
                    event.accepted = true;
                } else if (key === Qt.Key_Colon || key === Qt.Key_Period) {
                    if (root.typedColon())
                        event.accepted = true;
                } else if (key === Qt.Key_Tab || key === Qt.Key_Backtab) {
                    root.commitPartialAndToggle();
                    event.accepted = true;
                } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
                    root.confirmTime();
                    event.accepted = true;
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => {
                    dialRoot.forceActiveFocus();
                    root.commitPartial();
                    root.selectAt(mouse.x, mouse.y);
                }
                onPositionChanged: (mouse) => {
                    if (pressed)
                        root.selectAt(mouse.x, mouse.y);
                }
                onWheel: (wheel) => {
                    root.commitPartial();
                    root.stepTime(wheel.angleDelta.y > 0 ? 1 : -1);
                }
            }

            Canvas {
                id: dialCanvas
                width: root.dialSize
                height: root.dialSize

                property color discColor: Theme.surfaceContainerHigh
                property color tickColor: Theme.surfaceVariantText
                property color handleColor: Theme.primary
                property color handleTextColor: Theme.primaryText
                property int revision: root.dialRevision

                onDiscColorChanged: requestPaint()
                onTickColorChanged: requestPaint()
                onHandleColorChanged: requestPaint()
                onHandleTextColorChanged: requestPaint()
                onRevisionChanged: requestPaint()
                Component.onCompleted: requestPaint()

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();

                    const size = width;
                    const cx = size / 2;
                    const cy = size / 2;
                    const outerR = size / 2 - 12;
                    const innerR = outerR * 0.58;
                    const numR = outerR - 30;
                    const innerNumR = innerR - Theme.spacingXL;
                    const handleR = Theme.iconSizeMedium;
                    const hourMode = root.editMode === "hour";

                    ctx.textAlign = "center";
                    ctx.textBaseline = "middle";

                    // disc
                    ctx.beginPath();
                    ctx.arc(cx, cy, outerR + 12, 0, Math.PI * 2);
                    ctx.fillStyle = discColor;
                    ctx.fill();

                    if (hourMode) {
                        for (let i = 0; i < 12; i++) {
                            const a = (-90 + i * 30) * Math.PI / 180;
                            ctx.font = Math.round(Theme.fontSizeSmall) + "px " + Theme.fontFamily;
                            ctx.fillStyle = tickColor;
                            ctx.fillText(String(i === 0 ? (root.is12Hour ? 12 : 0) : i),
                                cx + numR * Math.cos(a),
                                cy + numR * Math.sin(a));

                            if (!root.is12Hour) {
                                ctx.fillText(String(i === 0 ? 12 : i + 12),
                                    cx + innerNumR * Math.cos(a),
                                    cy + innerNumR * Math.sin(a));
                            }
                        }
                    } else {
                        for (let i = 0; i < 12; i++) {
                            const a = (-90 + i * 30) * Math.PI / 180;
                            ctx.font = Math.round(Theme.fontSizeSmall) + "px " + Theme.fontFamily;
                            ctx.fillStyle = tickColor;
                            ctx.fillText(String(i * 5).padStart(2, "0"),
                                cx + numR * Math.cos(a),
                                cy + numR * Math.sin(a));
                        }
                    }

                    // selected position
                    const selA = root.dialAngle * Math.PI / 180;
                    const inner = hourMode && !root.is12Hour && root.draftHour24 >= 12;
                    const selR = inner ? innerNumR : numR;
                    const hx = cx + selR * Math.cos(selA);
                    const hy = cy + selR * Math.sin(selA);

                    // connector line
                    ctx.beginPath();
                    ctx.moveTo(cx, cy);
                    ctx.lineTo(hx, hy);
                    ctx.strokeStyle = Qt.rgba(handleColor.r, handleColor.g, handleColor.b, 0.4);
                    ctx.lineWidth = 3;
                    ctx.stroke();

                    // handle
                    ctx.beginPath();
                    ctx.arc(hx, hy, handleR, 0, Math.PI * 2);
                    ctx.fillStyle = handleColor;
                    ctx.fill();

                    // handle label
                    let val;
                    if (hourMode) {
                        val = root.is12Hour
                            ? String(root.toDisplay(root.draftHour24))
                            : String(root.draftHour24);
                    } else {
                        val = String(root.draftMinute).padStart(2, "0");
                    }
                    ctx.font = "bold " + Math.round(Theme.fontSizeMedium) + "px " + Theme.fontFamily;
                    ctx.fillStyle = handleTextColor;
                    ctx.fillText(val, hx, hy);
                }
            }

            // center readout — tap to type a time
            Column {
                anchors.centerIn: parent
                spacing: 0

                Item {
                    id: readoutBox
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: centerInput.width + 16
                    height: centerInput.height + 4

                    function readoutText() {
                        if (root.typedBuffer !== "")
                            return root.typedBuffer;
                        if (root.editMode === "hour")
                            return root.is12Hour
                                ? String(root.toDisplay(root.draftHour24))
                                : String(root.draftHour24);
                        return String(root.draftMinute).padStart(2, "0");
                    }

                    StyledRect {
                        anchors.fill: parent
                        radius: Theme.cornerRadius
                        color: Theme.surfaceContainerHighest
                        visible: centerInput.activeFocus
                    }

                    Text {
                        id: measurer
                        visible: false
                        text: centerInput.text
                        font: centerInput.font
                    }

                    TextInput {
                        id: centerInput
                        anchors.centerIn: parent
                        width: Math.max(measurer.implicitWidth + Theme.spacingXS + Theme.spacingXS, Theme.iconSize)
                        height: Theme.fontSizeXXLarge * 2
                        horizontalAlignment: TextInput.AlignHCenter
                        verticalAlignment: TextInput.AlignVCenter
                        font.pixelSize: activeFocus ? Theme.fontSizeXXLarge : Theme.fontSizeDisplay
                        font.weight: Font.Bold
                        color: root.inputError ? Theme.error : Theme.surfaceText
                        selectionColor: Theme.primary
                        selectedTextColor: Theme.primaryText
                        cursorVisible: activeFocus
                        text: readoutBox.readoutText()

                        onActiveFocusChanged: {
                            if (activeFocus)
                                selectAll();
                            else {
                                root.inputError = false;
                                text = Qt.binding(readoutBox.readoutText);
                                if (root.opened)
                                    dialRoot.forceActiveFocus();
                            }
                        }
                        onTextChanged: {
                            if (!activeFocus) centerBounce.restart();
                        }
                        Keys.onReturnPressed: if (root.applyTypedTime()) root.confirmTime()
                        Keys.onEnterPressed: if (root.applyTypedTime()) root.confirmTime()
                        Keys.onEscapePressed: {
                            root.inputError = false;
                            text = Qt.binding(readoutBox.readoutText);
                            dialRoot.forceActiveFocus();
                        }
                        Keys.onTabPressed: (event) => {
                            event.accepted = true;
                            root.applyTypedTime();
                            dialRoot.forceActiveFocus();
                            root.commitPartialAndToggle();
                        }
                        Keys.onBacktabPressed: (event) => {
                            event.accepted = true;
                            root.applyTypedTime();
                            dialRoot.forceActiveFocus();
                            root.commitPartialAndToggle();
                        }
                        onEditingFinished: root.applyTypedTime()

                        NumberAnimation on scale {
                            id: centerBounce
                            from: 0.86
                            to: 1.0
                            duration: 280
                            easing.type: Easing.OutBack
                        }
                    }

                    MouseArea {
                        anchors.centerIn: parent
                        width: centerInput.width + 2
                        height: 40
                        hoverEnabled: true
                        cursorShape: Qt.IBeamCursor
                        onWheel: (wheel) => {
                            root.commitPartial();
                            root.stepTime(wheel.angleDelta.y > 0 ? 1 : -1);
                        }
                        onClicked: {
                            centerInput.focus = true;
                            centerInput.selectAll();
                        }
                    }
                }
            }
        }

        // ---- Actions ----
        Row {
            width: parent.width
            spacing: Theme.spacingS

            DCommon.DButton {
                text: I18n.trFor("sleepTime", "Cancel")
                iconName: "close"
                backgroundColor: Theme.surfaceContainerHigh
                textColor: Theme.surfaceText
                width: (parent.width - parent.spacing) / 2
                buttonHeight: Theme.iconButtonSize
                onClicked: root.cancelTime()
            }

            DCommon.DButton {
                text: I18n.trFor("sleepTime", "Set time")
                iconName: "check"
                backgroundColor: Theme.primary
                textColor: Theme.primaryText
                width: (parent.width - parent.spacing) / 2
                buttonHeight: Theme.iconButtonSize
                onClicked: root.confirmTime()
            }
        }
    }
}
