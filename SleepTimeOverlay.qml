import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets as DCommon

// Fullscreen sleep overlay — one PanelWindow per screen (kp break-modal style).
// Shows the sleep end time (no countdown), a random sleep icon and quote.
// The bottom action extends awake time: it opens a duration picker
// (5/10/15/30/60 min); confirming requires holding the Return key or the
// chosen duration button for one full minute without leaving, and is
// possible only once per day (engine-enforced, persisted across restarts).
Item {
    id: rootOverlay

    property var pluginRoot: null
    property bool isOpen: false

    visible: isOpen

    // Random icon + quote per open
    readonly property var sleepIcons: ["bedtime", "nightlight", "hotel", "dark_mode", "self_improvement", "king_bed"]
    property string currentIcon: "bedtime"
    property string currentTip: ""

    // ── Duration picker / hold-to-confirm (shared by all screens) ──
    readonly property var extendOptions: [5, 10, 15, 30, 60]
    readonly property int holdRequiredMs: 60000
    property bool pickerOpen: false
    property int selectedMinutes: 0
    property bool holdActive: false
    property string holdSource: ""
    property real holdStartMs: 0
    property real holdProgress: 0
    property int holdRemainingSec: 60
    property string hintText: ""

    // Awake time still extendable today? The engine refreshes the plain
    // pluginRoot.extensionUsedToday bool every tick (and right after an
    // extension), so this binding stays loop-free and reactive.
    readonly property bool extensionAvailable: pluginRoot ? !pluginRoot.extensionUsedToday : false

    function pickMood() {
        const icons = rootOverlay.sleepIcons;
        currentIcon = icons[Math.floor(Math.random() * icons.length)];
        const tips = (pluginRoot && pluginRoot.activeTips) || [];
        if (tips.length > 0)
            currentTip = tips[Math.floor(Math.random() * tips.length)];
    }

    onIsOpenChanged: {
        if (isOpen)
            pickMood();
        else
            closePicker();
    }

    Component.onCompleted: {
        console.info("[sleep-time] overlay ready (extend picker)");
        pickMood();
    }

    function translatedTip() {
        if (currentTip === "" || !pluginRoot)
            return "";
        return pluginRoot.translateTip(currentTip);
    }

    // ── Picker / hold-to-confirm ───────────────────────────────────
    function openPicker() {
        if (!extensionAvailable)
            return;
        resetHoldState();
        selectedMinutes = 0;
        hintText = "";
        pickerOpen = true;
    }

    function closePicker() {
        pickerOpen = false;
        selectedMinutes = 0;
        resetHoldState();
        hintText = "";
    }

    function resetHoldState() {
        holdActive = false;
        holdSource = "";
        holdProgress = 0;
        holdRemainingSec = Math.ceil(holdRequiredMs / 1000);
    }

    function selectDuration(minutes) {
        selectedMinutes = minutes;
        hintText = "";
    }

    function startHold(source) {
        if (!pickerOpen)
            return;
        if (selectedMinutes <= 0) {
            flashHint(I18n.trFor("sleepTime", "Select a duration first"));
            return;
        }
        holdSource = source;
        holdStartMs = Date.now();
        holdActive = true;
        hintText = "";
    }

    function cancelHold(source) {
        if (!holdActive || holdSource !== source)
            return;
        const heldMs = Date.now() - holdStartMs;
        resetHoldState();
        if (heldMs > 1500)
            flashHint(I18n.trFor("sleepTime", "Released too early — hold for a full minute"));
    }

    function holdTick() {
        const elapsed = Date.now() - holdStartMs;
        holdProgress = Math.min(1, elapsed / holdRequiredMs);
        holdRemainingSec = Math.max(0, Math.ceil((holdRequiredMs - elapsed) / 1000));
        if (elapsed >= holdRequiredMs)
            confirmExtension();
    }

    function confirmExtension() {
        const minutes = selectedMinutes;
        closePicker();
        if (pluginRoot && pluginRoot.extendSession)
            pluginRoot.extendSession(minutes);
    }

    function flashHint(text) {
        hintText = text;
        hintTimer.restart();
    }

    Timer {
        id: holdTimer
        interval: 100
        repeat: true
        running: rootOverlay.holdActive
        onTriggered: rootOverlay.holdTick()
    }

    Timer {
        id: hintTimer
        interval: 2500
        onTriggered: rootOverlay.hintText = ""
    }

    Variants {
        model: Quickshell.screens

        delegate: PanelWindow {
            required property var modelData
            screen: modelData
            visible: rootOverlay.visible

            anchors {
                top: true; bottom: true; left: true; right: true
            }

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            exclusionMode: ExclusionMode.Ignore

            color: Theme.surface

            Item {
                id: safeArea
                property int _refreshTrigger: 0
                anchors.fill: parent
                anchors.topMargin: { safeArea._refreshTrigger; return getOffset("top"); }
                anchors.bottomMargin: { safeArea._refreshTrigger; return getOffset("bottom"); }
                anchors.leftMargin: { safeArea._refreshTrigger; return getOffset("left"); }
                anchors.rightMargin: { safeArea._refreshTrigger; return getOffset("right"); }
                focus: true

                // Esc dismisses the duration picker; Return/Enter confirm only
                // when held for a full minute with a duration selected. Neither
                // key extends awake time on its own anymore.
                Keys.onPressed: (event) => {
                    if (event.key === Qt.Key_Escape) {
                        if (rootOverlay.pickerOpen) {
                            rootOverlay.closePicker();
                            event.accepted = true;
                        }
                        return;
                    }
                    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                            && !event.isAutoRepeat && rootOverlay.pickerOpen) {
                        rootOverlay.startHold("key");
                        event.accepted = true;
                    }
                }

                Keys.onReleased: (event) => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (!event.isAutoRepeat)
                            rootOverlay.cancelHold("key");
                        event.accepted = true;
                    }
                }

                Column {
                    anchors.centerIn: parent
                    spacing: Theme.spacingL
                    visible: !rootOverlay.pickerOpen

                    DCommon.DIcon {
                        name: rootOverlay.currentIcon
                        size: Math.round(Theme.iconSizeLarge * 2.5)
                        color: Theme.primary
                        anchors.horizontalCenter: parent.horizontalCenter
                    }

                    StyledText {
                        text: I18n.trFor("sleepTime", "Sleep mode")
                        font.pixelSize: Theme.fontSizeXXLarge * 2
                        font.weight: Font.Bold
                        color: Theme.surfaceText
                        anchors.horizontalCenter: parent.horizontalCenter
                    }

                    // End time — deliberately no countdown
                    StyledText {
                        text: pluginRoot ? pluginRoot.formattedSessionEnd() : ""
                        font.pixelSize: Theme.fontSizeDisplayLarge * 2
                        font.weight: Font.Bold
                        isMonospace: true
                        color: Theme.primary
                        anchors.horizontalCenter: parent.horizontalCenter
                    }

                    Rectangle {
                        width: Theme.fontSizeLarge * 15
                        height: Theme.spacingS
                        radius: height / 2
                        color: Theme.withAlpha(Theme.surfaceContainerHighest, 0.85)
                        clip: true
                        anchors.horizontalCenter: parent.horizontalCenter

                        Rectangle {
                            width: parent.width * (pluginRoot ? pluginRoot.sessionProgressRemaining : 0)
                            height: parent.height
                            radius: height / 2
                            color: Theme.primary
                            Behavior on width { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                        }
                    }

                    StyledText {
                        text: I18n.trFor("sleepTime", "Winding down until %1").arg(pluginRoot ? pluginRoot.formattedSessionEnd() : "")
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        anchors.horizontalCenter: parent.horizontalCenter
                    }

                    StyledText {
                        text: rootOverlay.translatedTip()
                        font.pixelSize: Theme.fontSizeLarge
                        color: Theme.surfaceVariantText
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: rootOverlay.currentTip !== ""
                    }
                }

                // ── Duration picker ─────────────────────────────────
                Column {
                    id: pickerColumn
                    anchors.centerIn: parent
                    visible: rootOverlay.pickerOpen
                    width: Math.min(safeArea.width - Theme.spacingXL * 2, 460)
                    spacing: Theme.spacingL

                    StyledText {
                        text: I18n.trFor("sleepTime", "Winding down until %1").arg(pluginRoot ? pluginRoot.formattedSessionEnd() : "")
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        anchors.horizontalCenter: parent.horizontalCenter
                    }

                    StyledText {
                        text: I18n.trFor("sleepTime", "How much more awake time do you need?")
                        font.pixelSize: Theme.fontSizeXLarge
                        font.weight: Font.Bold
                        color: Theme.surfaceText
                        wrapMode: Text.WordWrap
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                    }

                    Row {
                        id: durationRow
                        width: parent.width
                        spacing: Theme.spacingS
                        anchors.horizontalCenter: parent.horizontalCenter

                        Repeater {
                            model: rootOverlay.extendOptions

                            delegate: MouseArea {
                                id: durationButton
                                required property int modelData

                                readonly property bool isSelected: rootOverlay.selectedMinutes === modelData
                                readonly property bool isHoldTarget: rootOverlay.holdActive && rootOverlay.holdSource === "mouse" && isSelected

                                width: (durationRow.width - durationRow.spacing * (rootOverlay.extendOptions.length - 1)) / rootOverlay.extendOptions.length
                                height: 56
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                // Pressing selects; keeping it pressed for a
                                // full minute confirms. Leaving or releasing
                                // early cancels the confirmation.
                                onPressed: (mouse) => {
                                    mouse.accepted = true;
                                    rootOverlay.selectDuration(modelData);
                                    rootOverlay.startHold("mouse");
                                }
                                onReleased: (mouse) => rootOverlay.cancelHold("mouse")
                                onCanceled: rootOverlay.cancelHold("mouse")
                                onExited: rootOverlay.cancelHold("mouse")

                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.cornerRadius
                                    color: durationButton.isSelected
                                           ? Theme.withAlpha(Theme.primary, 0.18)
                                           : Theme.withAlpha(Theme.surfaceContainerHighest, 0.85)
                                    border.width: durationButton.isSelected ? 2 : 0
                                    border.color: Theme.primary

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: parent.width * (durationButton.isHoldTarget ? rootOverlay.holdProgress : 0)
                                        radius: Theme.cornerRadius
                                        color: Theme.withAlpha(Theme.primary, 0.35)
                                        visible: durationButton.isHoldTarget
                                        Behavior on width { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                                    }
                                }

                                StyledText {
                                    anchors.centerIn: parent
                                    text: durationButton.modelData + " " + I18n.trFor("sleepTime", "min")
                                    font.pixelSize: Theme.fontSizeMedium
                                    font.weight: durationButton.isSelected ? Font.Bold : Font.Medium
                                    color: durationButton.isSelected ? Theme.primary : Theme.surfaceText
                                }
                            }
                        }
                    }

                    StyledText {
                        text: I18n.trFor("sleepTime", "To confirm, hold the Return key or your chosen button for one minute.")
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                    }

                    Rectangle {
                        visible: rootOverlay.holdActive
                        width: Theme.fontSizeXXLarge * 10
                        height: Theme.spacingS
                        radius: height / 2
                        color: Theme.withAlpha(Theme.surfaceContainerHighest, 0.85)
                        anchors.horizontalCenter: parent.horizontalCenter

                        Rectangle {
                            width: parent.width * rootOverlay.holdProgress
                            height: parent.height
                            radius: height / 2
                            color: Theme.primary
                            Behavior on width { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                        }
                    }

                    StyledText {
                        visible: rootOverlay.holdActive
                        text: I18n.trFor("sleepTime", "Keep holding… %1s").arg(rootOverlay.holdRemainingSec)
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.Medium
                        color: Theme.primary
                        anchors.horizontalCenter: parent.horizontalCenter
                    }

                    StyledText {
                        visible: rootOverlay.hintText !== ""
                        text: rootOverlay.hintText
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.warning
                        wrapMode: Text.WordWrap
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                    }
                }

                // ── Bottom actions — kp skip-action style ────────────
                MouseArea {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottomMargin: Theme.spacingXL
                    width: extendActionText.width + Theme.spacingXL * 2
                    height: extendActionText.height + Theme.spacingXL * 2
                    visible: !rootOverlay.pickerOpen
                             && (pluginRoot ? pluginRoot.allowSnooze : true)
                             && rootOverlay.extensionAvailable
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true

                    onClicked: rootOverlay.openPicker()

                    StyledText {
                        id: extendActionText
                        anchors.centerIn: parent
                        text: I18n.trFor("sleepTime", "Extend awake time")
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        opacity: parent.containsMouse ? 0.6 : 0.2
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                    }
                }

                StyledText {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottomMargin: Theme.spacingXL + 10
                    visible: !rootOverlay.pickerOpen
                             && (pluginRoot ? pluginRoot.allowSnooze : true)
                             && !rootOverlay.extensionAvailable
                    text: I18n.trFor("sleepTime", "Awake time already extended today")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    opacity: 0.25
                }

                MouseArea {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottomMargin: Theme.spacingXL
                    width: cancelActionText.width + Theme.spacingXL * 2
                    height: cancelActionText.height + Theme.spacingXL * 2
                    visible: rootOverlay.pickerOpen
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true

                    onClicked: rootOverlay.closePicker()

                    StyledText {
                        id: cancelActionText
                        anchors.centerIn: parent
                        text: I18n.trFor("sleepTime", "Cancel") + " · Esc"
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        opacity: parent.containsMouse ? 0.6 : 0.2
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                    }
                }
            }

            function getOffset(edge) {
                if (typeof SettingsData === "undefined") return 0;
                let offset = 0;
                if (SettingsData.barConfigs) {
                    SettingsData.barConfigs.forEach(cfg => {
                        if (!cfg.enabled || !cfg.visible) return;
                        let onThisScreen = (!cfg.screenPreferences || cfg.screenPreferences.includes("all")) ? true : cfg.screenPreferences.includes(modelData.name);
                        if (!onThisScreen) return;
                        let edgeMatch = (edge === "top" && cfg.position === 0) || (edge === "bottom" && cfg.position === 1) || (edge === "left" && cfg.position === 2) || (edge === "right" && cfg.position === 3);
                        if (edgeMatch) {
                            let thickness = SettingsData.frameEnabled ? SettingsData.frameBarSize : Math.max(20, 26 + (cfg.innerPadding ?? 4) * 0.6) + (cfg.innerPadding ?? 4) + 4 + (cfg.spacing ?? 4) + ((typeof Theme !== "undefined" && Theme.isConnectedEffect) ? 0 : (cfg.bottomGap ?? 0));
                            offset = Math.max(offset, thickness);
                        }
                    });
                }
                if (SettingsData.dockEnabled && modelData === Quickshell.screens[0]) {
                    let edgeMatch = (edge === "top" && SettingsData.dockPosition === 0) || (edge === "bottom" && SettingsData.dockPosition === 1) || (edge === "left" && SettingsData.dockPosition === 2) || (edge === "right" && SettingsData.dockPosition === 3);
                    if (edgeMatch) {
                        let thickness = (SettingsData.dockIconSize ?? 40) + (SettingsData.dockSpacing ?? 4) * 2 + (SettingsData.dockBorderEnabled ? (SettingsData.dockBorderThickness ?? 1) : 0) * 2 + (SettingsData.dockBottomGap ?? 0) + ((typeof Theme !== "undefined" && Theme.isConnectedEffect) ? 0 : (SettingsData.dockMargin ?? 0)) + 8;
                        offset = Math.max(offset, thickness);
                    }
                }
                return offset;
            }

            Connections {
                target: (typeof SettingsData !== "undefined") ? SettingsData : null
                ignoreUnknownSignals: true
                function onBarConfigsChanged() { safeArea._refreshTrigger++; }
                function onDockEnabledChanged() { safeArea._refreshTrigger++; }
                function onDockPositionChanged() { safeArea._refreshTrigger++; }
            }
        }
    }
}
