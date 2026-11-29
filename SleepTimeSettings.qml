import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets as DCommon
import qs.Modules.Plugins
import "./dms-common"
import "."

PluginSettings {
    id: root
    pluginId: "sleepTime"

    // ── Helpers ─────────────────────────────────────────────────────
    function pad2(n) {
        return n < 10 ? "0" + n : "" + n;
    }

    function toInt(value, fallback) {
        const n = parseInt(value, 10);
        return isNaN(n) ? fallback : n;
    }

    function timeStringToMinutes(value) {
        const m = /^(\d{1,2}):(\d{2})$/.exec(String(value === undefined || value === null ? "" : value).trim());
        if (!m)
            return -1;
        const h = parseInt(m[1], 10);
        const min = parseInt(m[2], 10);
        if (h > 23 || min > 59)
            return -1;
        return h * 60 + min;
    }

    function computeIs12Hour() {
        const format = String(root.loadValue("hourFormat", "system"));
        if (format === "12") return true;
        if (format === "24") return false;
        try {
            const probe = new Date();
            probe.setHours(15, 0, 0, 0);
            const shortTime = probe.toLocaleTimeString(Qt.locale(), Locale.ShortFormat);
            return /[APap]\.?\s?[Mm]\.?$/.test(shortTime.trim());
        } catch (e) {
            return false;
        }
    }

    function formatDateKey(date) {
        const year = date.getFullYear();
        const month = (date.getMonth() + 1).toString().padStart(2, "0");
        const day = date.getDate().toString().padStart(2, "0");
        return year + "-" + month + "-" + day;
    }

    // ── Time values (display) ───────────────────────────────────────
    property string startTimeValue: "21:00"
    property string endTimeValue: "07:00"
    property string dialMode: "start"

    readonly property int startMin: root.timeStringToMinutes(root.startTimeValue)
    readonly property int endMin: root.timeStringToMinutes(root.endTimeValue)

    function windowDurationText() {
        if (root.startMin < 0 || root.endMin < 0 || root.startMin === root.endMin)
            return "";
        const diff = (root.endMin - root.startMin + 1440) % 1440;
        const h = Math.floor(diff / 60);
        const m = diff % 60;
        let out = "";
        if (h > 0)
            out += h + " " + I18n.trFor("sleepTime", "hour");
        if (m > 0)
            out += (out === "" ? "" : " ") + m + " " + I18n.trFor("sleepTime", "min");
        return out;
    }

    function reloadTimeValues() {
        root.startTimeValue = String(root.loadValue("startTime", "21:00"));
        root.endTimeValue = String(root.loadValue("endTime", "07:00"));
    }

    Timer {
        id: initTimer
        interval: 400
        repeat: true
        running: true
        onTriggered: {
            if (pluginService) {
                running = false;
                root.reloadTimeValues();
                root.refreshStats();
            }
        }
    }

    // Every removed state key emits pluginStateChanged, so a burst (stats
    // reset, load-time pruning) must collapse into one stats scan.
    Timer {
        id: statsRefreshTimer
        interval: 0
        onTriggered: root.refreshStats()
    }

    Connections {
        target: PluginService
        ignoreUnknownSignals: true
        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === "sleepTime")
                root.reloadTimeValues();
        }
        function onPluginStateChanged(changedPluginId) {
            if (changedPluginId === "sleepTime")
                statsRefreshTimer.restart();
        }
    }

    // ── Time picker popup ───────────────────────────────────────────
    function openDial(mode) {
        root.dialMode = mode;
        const current = String(mode === "start" ? root.startTimeValue : root.endTimeValue);
        const mins = root.timeStringToMinutes(current);
        timeDial.is12Hour = root.computeIs12Hour();
        if (mins >= 0)
            timeDial.openWith(Math.floor(mins / 60) % 24, mins % 60);
        else
            timeDial.openWith(mode === "start" ? 21 : 7, 0);
    }

    TimePickerDial {
        id: timeDial

        onTimePicked: (hour24, minute) => {
            const value = root.pad2(hour24) + ":" + root.pad2(minute);
            root.saveValue(root.dialMode === "start" ? "startTime" : "endTime", value);
            root.reloadTimeValues();
        }
    }

    // ── Statistics ──────────────────────────────────────────────────
    property var stats: ({ today: 0, week: 0, total: 0 })
    property var last7Nights: []

    function refreshStats() {
        if (!pluginService)
            return;
        const today = new Date();
        const todayKey = root.formatDateKey(today);
        let weekTotal = 0;
        let total = 0;

        for (let d = 0; d < 365; d++) {
            const date = new Date(today);
            date.setDate(today.getDate() - d);
            const dateKey = root.formatDateKey(date);
            const count = pluginService.loadPluginState(root.pluginId, "nights-" + dateKey, 0) || 0;
            total += count;
            if (d < 7)
                weekTotal += count;
        }

        let data = [];
        for (let i = 6; i >= 0; i--) {
            const date = new Date(today);
            date.setDate(today.getDate() - i);
            const dateKey = root.formatDateKey(date);
            const count = pluginService.loadPluginState(root.pluginId, "nights-" + dateKey, 0) || 0;
            data.push({
                date: dateKey,
                count: count,
                dayLabel: i === 0
                    ? I18n.trFor("sleepTime", "Today")
                    : [I18n.trFor("sleepTime", "Sun"), I18n.trFor("sleepTime", "Mon"), I18n.trFor("sleepTime", "Tue"), I18n.trFor("sleepTime", "Wed"), I18n.trFor("sleepTime", "Thu"), I18n.trFor("sleepTime", "Fri"), I18n.trFor("sleepTime", "Sat")][date.getDay()]
            });
        }

        root.stats = {
            today: pluginService.loadPluginState(root.pluginId, "nights-" + todayKey, 0) || 0,
            week: weekTotal,
            total: total
        };
        root.last7Nights = data;
    }

    function resetStats() {
        if (!pluginService)
            return;
        const today = new Date();
        for (let d = 0; d < 400; d++) {
            const date = new Date(today);
            date.setDate(today.getDate() - d);
            const key = "nights-" + root.formatDateKey(date);
            // Only keys that exist — removal emits per call
            if (pluginService.loadPluginState(root.pluginId, key, null) === null)
                continue;
            pluginService.removePluginStateKey(root.pluginId, key);
        }
        root.refreshStats();
    }

    Component.onCompleted: root.refreshStats()

    // ── Header ──────────────────────────────────────────────────────
    StyledText {
        width: parent.width
        text: I18n.trFor("sleepTime", "Sleep Time Settings")
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Bold
        color: Theme.surfaceText
    }

    StyledText {
        width: parent.width
        text: I18n.trFor("sleepTime", "Block distractions during your sleep window with a fullscreen overlay, quotes, and snooze")
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    // ── Sleep window card ───────────────────────────────────────────
    StyledRect {
        width: parent.width
        height: windowColumn.implicitHeight + Theme.spacingL * 2
        radius: Theme.cornerRadius
        color: Theme.surfaceContainerHigh

        Column {
            id: windowColumn
            anchors.fill: parent
            anchors.margins: Theme.spacingL
            spacing: Theme.spacingM

            StyledText {
                text: I18n.trFor("sleepTime", "Sleep window")
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Medium
                color: Theme.surfaceText
            }

            Repeater {
                model: [
                    { key: "startTime", label: I18n.trFor("sleepTime", "Start time"), iconName: "bedtime" },
                    { key: "endTime", label: I18n.trFor("sleepTime", "End time"), iconName: "wb_twilight" }
                ]

                delegate: Rectangle {
                    required property var modelData
                    width: parent.width
                    height: Theme.fontSizeXXLarge + Theme.spacingXL
                    radius: Theme.cornerRadius
                    color: rowArea.containsMouse ? Theme.withAlpha(Theme.primary, 0.08) : Theme.surfaceContainerHighest
                    Behavior on color { ColorAnimation { duration: 150 } }

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.spacingM
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingM

                        DCommon.DIcon {
                            name: modelData.iconName
                            size: Theme.iconSize
                            color: Theme.primary
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            text: modelData.label
                            font.pixelSize: Theme.fontSizeLarge
                            font.weight: Font.Medium
                            color: Theme.surfaceText
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.spacingM
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingS

                        StyledText {
                            text: modelData.key === "startTime" ? root.startTimeValue : root.endTimeValue
                            font.pixelSize: Theme.fontSizeLarge
                            font.weight: Font.Bold
                            color: Theme.primary
                            isMonospace: true
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        DCommon.DIcon {
                            name: "edit"
                            size: Theme.iconSize - 2
                            color: Theme.surfaceVariantText
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openDial(modelData.key)
                    }
                }
            }

            Row {
                spacing: Theme.spacingS

                DCommon.DIcon {
                    name: root.startMin === root.endMin ? "warning" : "info"
                    size: Theme.iconSize - 4
                    color: root.startMin === root.endMin ? Theme.warning : Theme.surfaceVariantText
                    anchors.verticalCenter: parent.verticalCenter
                }

                StyledText {
                    text: root.startMin === root.endMin
                        ? I18n.trFor("sleepTime", "Start and end time are equal — the window is disabled")
                        : root.startTimeValue + " – " + root.endTimeValue + " (" + root.windowDurationText() + ")"
                    font.pixelSize: Theme.fontSizeSmall
                    color: root.startMin === root.endMin ? Theme.warning : Theme.surfaceVariantText
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }

    // ── Behavior card ───────────────────────────────────────────────
    StyledRect {
        width: parent.width
        height: behaviorColumn.implicitHeight + Theme.spacingL * 2
        radius: Theme.cornerRadius
        color: Theme.surfaceContainerHigh

        Column {
            id: behaviorColumn
            anchors.fill: parent
            anchors.margins: Theme.spacingL
            spacing: Theme.spacingM

            StyledText {
                text: I18n.trFor("sleepTime", "Behavior")
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Medium
                color: Theme.surfaceText
            }

            ToggleSetting {
                settingKey: "fullscreenOverlayEnabled"
                label: I18n.trFor("sleepTime", "Fullscreen sleep overlay")
                description: I18n.trFor("sleepTime", "Show a blocking fullscreen overlay on all screens during the sleep window")
                defaultValue: true
            }

            ToggleSetting {
                settingKey: "allowSnooze"
                label: I18n.trFor("sleepTime", "Allow extending")
                description: I18n.trFor("sleepTime", "Show the extend button on the overlay; awake time can be extended once per day")
                defaultValue: true
            }

            SliderSetting {
                settingKey: "snoozeMinutes"
                label: I18n.trFor("sleepTime", "Snooze duration")
                description: I18n.trFor("sleepTime", "Duration used when extending via IPC; the overlay picker always offers 5–60 min")
                defaultValue: 5
                minimum: 1
                maximum: 15
                unit: I18n.trFor("sleepTime", "m")
            }

            ToggleSetting {
                settingKey: "notifyOnStartEnd"
                label: I18n.trFor("sleepTime", "Notifications")
                description: I18n.trFor("sleepTime", "Notify when the sleep session starts and ends (respects Do Not Disturb)")
                defaultValue: true
            }

            ToggleSetting {
                settingKey: "autoSetDND"
                label: I18n.trFor("sleepTime", "Do Not Disturb during sleep")
                description: I18n.trFor("sleepTime", "Automatically enable Do Not Disturb while the sleep session runs")
                defaultValue: false
            }

            ToggleSetting {
                settingKey: "pauseMedia"
                label: I18n.trFor("sleepTime", "Pause media")
                description: I18n.trFor("sleepTime", "Pause all playing media whenever the overlay appears — at session start and when it returns after an extension")
                defaultValue: true
            }

            ToggleSetting {
                settingKey: "soundsEnabled"
                label: I18n.trFor("sleepTime", "Sounds")
                description: I18n.trFor("sleepTime", "Play a short sound when the session starts and ends")
                defaultValue: false
            }

            SelectionSetting {
                settingKey: "hourFormat"
                label: I18n.trFor("sleepTime", "Hour format")
                description: I18n.trFor("sleepTime", "\"System\" follows your locale. Used for the pill, overlay, and popout times.")
                options: [
                    { label: I18n.trFor("sleepTime", "System"), value: "system" },
                    { label: I18n.trFor("sleepTime", "12-hour"), value: "12" },
                    { label: I18n.trFor("sleepTime", "24-hour"), value: "24" }
                ]
                defaultValue: "system"
            }
        }
    }

    // ── Schedule card ───────────────────────────────────────────────
    StyledRect {
        width: parent.width
        height: scheduleColumn.implicitHeight + Theme.spacingL * 2
        radius: Theme.cornerRadius
        color: Theme.surfaceContainerHigh

        Column {
            id: scheduleColumn
            anchors.fill: parent
            anchors.margins: Theme.spacingL
            spacing: Theme.spacingM

            StyledText {
                text: I18n.trFor("sleepTime", "Schedule")
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Medium
                color: Theme.surfaceText
            }

            StyledText {
                text: I18n.trFor("sleepTime", "Active days")
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Font.Medium
                color: Theme.surfaceText
            }

            StyledText {
                text: I18n.trFor("sleepTime", "A window belongs to the day it starts. Overnight windows run into the next morning.")
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                width: parent.width
                wrapMode: Text.WordWrap
            }

            DayChipsRow {
                width: parent.width
            }

            ToggleSetting {
                settingKey: "enablePreBedReminder"
                label: I18n.trFor("sleepTime", "Pre-bed reminder")
                description: I18n.trFor("sleepTime", "Notify shortly before the sleep window starts")
                defaultValue: true
            }

            SliderSetting {
                settingKey: "preBedReminderMinutes"
                label: I18n.trFor("sleepTime", "Reminder lead time")
                description: I18n.trFor("sleepTime", "Minutes before the window starts")
                defaultValue: 15
                minimum: 5
                maximum: 60
                unit: I18n.trFor("sleepTime", "m")
            }
        }
    }

    // ── Phrases card ────────────────────────────────────────────────
    SettingsCard {
        SectionTitle {
            text: I18n.trFor("sleepTime", "Phrases")
            icon: "format_quote"
        }

        SelectionSetting {
            settingKey: "phraseLanguage"
            label: I18n.trFor("sleepTime", "Quote language")
            description: I18n.trFor("sleepTime", "Language of the sleep quotes shown on the overlay")
            defaultValue: "system"
            options: [
                { label: I18n.trFor("sleepTime", "System"), value: "system" },
                { label: "العربية", value: "ar" },
                { label: "Български", value: "bg" },
                { label: "Deutsch", value: "de" },
                { label: "Esperanto", value: "eo" },
                { label: "Español", value: "es" },
                { label: "فارسی", value: "fa" },
                { label: "Français", value: "fr" },
                { label: "עברית", value: "he" },
                { label: "Magyar", value: "hu" },
                { label: "Italiano", value: "it" },
                { label: "日本語", value: "ja" },
                { label: "한국어", value: "ko" },
                { label: "Nederlands", value: "nl" },
                { label: "Polski", value: "pl" },
                { label: "Português", value: "pt" },
                { label: "Русский", value: "ru" },
                { label: "Svenska", value: "sv" },
                { label: "Türkçe", value: "tr" },
                { label: "Українська", value: "uk" },
                { label: "Tiếng Việt", value: "vi" },
                { label: "中文（简体）", value: "zh_CN" },
                { label: "中文（繁體）", value: "zh_TW" },
                { label: "English", value: "en" }
            ]
        }
    }

    // ── Statistics card ─────────────────────────────────────────────
    SettingsCard {
        SectionTitle {
            text: I18n.trFor("sleepTime", "Statistics")
            icon: "bar_chart"
        }

        StyledText {
            width: parent.width
            text: I18n.trFor("sleepTime", "Counts each sleep session that runs to its scheduled end. Ending early does not count, and an overnight window is booked on the morning it ends.")
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        Column {
            width: parent.width - Theme.spacingM * 2
            x: Theme.spacingM
            spacing: Theme.spacingS

            Row {
                width: parent.width
                spacing: Theme.spacingS

                InfoTile {
                    width: (parent.width - parent.spacing) / 2
                    label: I18n.trFor("sleepTime", "Ended today")
                    value: root.stats.today + " " + I18n.trFor("sleepTime", "nights")
                    iconName: "today"
                    accentColor: Theme.primary
                }

                InfoTile {
                    width: (parent.width - parent.spacing) / 2
                    label: I18n.trFor("sleepTime", "Last 7 days")
                    value: root.stats.week + " " + I18n.trFor("sleepTime", "nights")
                    iconName: "date_range"
                    accentColor: Theme.info
                }
            }

            Row {
                width: parent.width
                spacing: Theme.spacingS

                InfoTile {
                    width: (parent.width - parent.spacing) / 2
                    label: I18n.trFor("sleepTime", "Last 400 days")
                    value: root.stats.total + " " + I18n.trFor("sleepTime", "nights")
                    iconName: "analytics"
                    accentColor: Theme.success
                }

                InfoTile {
                    width: (parent.width - parent.spacing) / 2
                    label: I18n.trFor("sleepTime", "Extend per day")
                    value: "1"
                    iconName: "snooze"
                    accentColor: Theme.warning
                }
            }

            StyledText {
                text: I18n.trFor("sleepTime", "Nights per day, last 7 days")
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
                color: Theme.surfaceVariantText
            }

            Row {
                width: parent.width
                spacing: Theme.spacingXS
                height: Theme.iconSizeLarge + Theme.spacingXL + Theme.spacingXS

                Repeater {
                    model: root.last7Nights

                    Item {
                        width: (parent.width - (parent.spacing * 6)) / 7
                        height: parent.height

                        Column {
                            anchors.fill: parent
                            spacing: Theme.spacingXS

                            Item {
                                width: parent.width
                                height: Theme.iconSizeLarge + Theme.spacingS

                                Rectangle {
                                    width: parent.width
                                    height: 2
                                    anchors.bottom: parent.bottom
                                    radius: 1
                                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.2)
                                }

                                Rectangle {
                                    width: parent.width
                                    height: {
                                        let maxCount = 1;
                                        for (let i = 0; i < root.last7Nights.length; i++) {
                                            if (root.last7Nights[i].count > maxCount)
                                                maxCount = root.last7Nights[i].count;
                                        }
                                        const barHeight = (modelData.count / maxCount) * (parent.height - 2);
                                        return Math.max(barHeight, modelData.count > 0 ? 4 : 0);
                                    }
                                    anchors.bottom: parent.bottom
                                    radius: 2
                                    color: modelData.dayLabel === I18n.trFor("sleepTime", "Today")
                                        ? Theme.primary
                                        : Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.6)

                                    StyledText {
                                        text: modelData.count > 0 ? modelData.count : ""
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.primaryText
                                        anchors.centerIn: parent
                                        visible: modelData.count > 0 && parent.height > 12
                                    }
                                }
                            }

                            StyledText {
                                text: modelData.dayLabel
                                font.pixelSize: Theme.fontSizeSmall
                                color: modelData.dayLabel === I18n.trFor("sleepTime", "Today") ? Theme.surfaceText : Theme.surfaceVariantText
                                horizontalAlignment: Text.AlignHCenter
                                width: parent.width
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }

            Row {
                width: parent.width
                spacing: Theme.spacingS

                DCommon.DButton {
                    text: I18n.trFor("sleepTime", "Refresh")
                    iconName: "refresh"
                    backgroundColor: Theme.surfaceContainerHigh
                    textColor: Theme.surfaceText
                    width: (parent.width - parent.spacing) / 2
                    buttonHeight: Theme.iconSizeLarge
                    onClicked: root.refreshStats()
                }

                DCommon.DButton {
                    text: I18n.trFor("sleepTime", "Reset Stats")
                    iconName: "delete_sweep"
                    backgroundColor: Theme.withAlpha(Theme.error, 0.15)
                    textColor: Theme.error
                    width: (parent.width - parent.spacing) / 2
                    buttonHeight: Theme.iconSizeLarge
                    onClicked: root.resetStats()
                }
            }
        }
    }

    // ── About card ──────────────────────────────────────────────────
    StyledRect {
        width: parent.width
        height: aboutColumn.implicitHeight + Theme.spacingL * 2
        radius: Theme.cornerRadius
        color: Theme.surface

        Column {
            id: aboutColumn
            anchors.fill: parent
            anchors.margins: Theme.spacingL
            spacing: Theme.spacingM

            Row {
                spacing: Theme.spacingM

                DCommon.DIcon {
                    name: "info"
                    size: Theme.iconSize
                    color: Theme.primary
                    anchors.verticalCenter: parent.verticalCenter
                }

                StyledText {
                    text: I18n.trFor("sleepTime", "About Sleep Time")
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.Medium
                    color: Theme.surfaceText
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            StyledText {
                text: I18n.trFor("sleepTime", "Sleep Time keeps your evenings distraction-free. At the start time a fullscreen overlay covers every screen with a sleep quote and the end time — no countdown ticking. Press Extend awake time, pick 5 to 60 minutes, then hold the Return key or the button for one full minute to confirm — the overlay hides for that time and comes back afterwards. Awake time can be extended only once a day; restarting the shell or rebooting the device does not reset it. Wait until the end time and the overlay disappears on its own.")
                    + "\n\n" + I18n.trFor("sleepTime", "• Window: %1").arg(root.startTimeValue + " – " + root.endTimeValue)
                    + "\n" + I18n.trFor("sleepTime", "• Extend: 5–60 min, once per day, hold 1 minute to confirm")
                    + "\n" + I18n.trFor("sleepTime", "• Esc closes the duration picker")
                    + "\n" + I18n.trFor("sleepTime", "• Sessions ended naturally are counted as nights in the statistics")
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
                width: parent.width
                lineHeight: 1.4
            }
        }
    }

    // ── Day chips row (active days) ─────────────────────────────────
    component DayChipsRow: Item {
        id: dayChips

        property var days: [0, 1, 2, 3, 4, 5, 6]

        function loadValue() {
            const stored = dayChips.safeList(root.loadValue("activeDays", [0, 1, 2, 3, 4, 5, 6]));
            dayChips.days = stored;
        }

        function safeList(value) {
            let list = Array.isArray(value) ? value.map(d => parseInt(d, 10)).filter(d => d >= 0 && d <= 6) : null;
            if (!list || list.length === 0)
                list = [0, 1, 2, 3, 4, 5, 6];
            return list.slice().sort((a, b) => a - b);
        }

        function toggleDay(d) {
            let list = dayChips.days.slice();
            const idx = list.indexOf(d);
            if (idx >= 0) {
                if (list.length === 1)
                    return;
                list.splice(idx, 1);
            } else {
                list.push(d);
            }
            list.sort((a, b) => a - b);
            root.saveValue("activeDays", list);
            dayChips.days = list;
        }

        Component.onCompleted: dayChips.loadValue()

        implicitHeight: Theme.iconSizeLarge + Theme.spacingXS

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacingS

            Repeater {
                model: [
                    { d: 1, label: I18n.trFor("sleepTime", "Mon") },
                    { d: 2, label: I18n.trFor("sleepTime", "Tue") },
                    { d: 3, label: I18n.trFor("sleepTime", "Wed") },
                    { d: 4, label: I18n.trFor("sleepTime", "Thu") },
                    { d: 5, label: I18n.trFor("sleepTime", "Fri") },
                    { d: 6, label: I18n.trFor("sleepTime", "Sat") },
                    { d: 0, label: I18n.trFor("sleepTime", "Sun") }
                ]

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool on: dayChips.days.includes(modelData.d)
                    width: chipText.implicitWidth + Theme.spacingL + Theme.spacingXS
                    height: Theme.iconSizeLarge + Theme.spacingXS
                    radius: height / 2
                    color: on ? Theme.primary : Theme.surfaceContainerHighest
                    Behavior on color { ColorAnimation { duration: 150 } }

                    StyledText {
                        id: chipText
                        anchors.centerIn: parent
                        text: parent.modelData.label
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: parent.on ? Font.Bold : Font.Medium
                        color: parent.on ? Theme.primaryText : Theme.surfaceVariantText
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: dayChips.toggleDay(parent.modelData.d)
                    }
                }
            }
        }
    }
}
