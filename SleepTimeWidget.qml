import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets as DCommon
import qs.Modules.Plugins
import "."

PluginComponent {
    id: root

    // ── Setting helpers ─────────────────────────────────────────────
    function toIntSetting(value, fallback, minValue, maxValue) {
        const raw = (typeof value === "number") ? value : parseFloat(String(value).replace(",", "."));
        if (isNaN(raw))
            return fallback;
        return Math.max(minValue, Math.min(maxValue, Math.round(raw)));
    }

    function parseTimeToMinutes(value, fallback) {
        const m = /^(\d{1,2}):(\d{2})$/.exec(String(value === undefined || value === null ? "" : value).trim());
        if (!m)
            return fallback;
        const h = parseInt(m[1], 10);
        const min = parseInt(m[2], 10);
        if (h > 23 || min > 59)
            return fallback;
        return h * 60 + min;
    }

    function parseActiveDays(value) {
        let list = Array.isArray(value) ? value.map(d => parseInt(d, 10)).filter(d => d >= 0 && d <= 6) : null;
        if (!list || list.length === 0)
            list = [0, 1, 2, 3, 4, 5, 6];
        return list.slice().sort((a, b) => a - b);
    }

    // ── Settings ────────────────────────────────────────────────────
    property int startTimeMinutes: parseTimeToMinutes(pluginData.startTime, 21 * 60)
    property int endTimeMinutes: parseTimeToMinutes(pluginData.endTime, 7 * 60)
    property string hourFormat: pluginData.hourFormat ?? "system"
    property bool fullscreenOverlayEnabled: pluginData.fullscreenOverlayEnabled ?? true
    property bool allowSnooze: pluginData.allowSnooze ?? true
    property int snoozeMinutes: toIntSetting(pluginData.snoozeMinutes, 5, 1, 15)
    property bool autoSetDND: pluginData.autoSetDND ?? false
    property bool pauseMedia: pluginData.pauseMedia ?? true
    property bool soundsEnabled: pluginData.soundsEnabled ?? false
    property bool notifyOnStartEnd: pluginData.notifyOnStartEnd ?? true
    property var activeDaysList: parseActiveDays(pluginData.activeDays)
    property bool enablePreBedReminder: pluginData.enablePreBedReminder ?? true
    property int preBedReminderMinutes: toIntSetting(pluginData.preBedReminderMinutes, 15, 5, 60)

    // English quote keys; translated at render time via I18n.trFor(..., "tips")
    readonly property var sleepTips: [
        "Put your phone away — tomorrow can wait.",
        "Breathe out slowly. Let the day go.",
        "The screen can rest. So can you.",
        "Dim the lights and let your mind settle.",
        "A calm mind is the best pillow.",
        "Tomorrow is a fresh start. Sleep well.",
        "Stretch, sigh, and sink into rest.",
        "Nothing urgent happens at this hour.",
        "Let your thoughts drift like clouds.",
        "You did enough today. Rest now.",
        "Darkness tells your body it is time.",
        "Sweet dreams are made of quiet rooms."
    ]

    // ── Phrase language ─────────────────────────────────────────────
    // "system" keeps the original behavior: sleepTips keys translated
    // through I18n.trFor. An explicit language loads the matching
    // translations/<lang>.json table so the quote language can differ
    // from the system language (kp pattern).
    property string phraseLanguage: pluginData.phraseLanguage ?? "system"
    property var phraseTips: []
    property var phraseCandidates: []
    property int phraseCandidateIndex: 0

    onPhraseLanguageChanged: root.loadPhrases()

    readonly property var activeTips: {
        if (root.phraseLanguage !== "system" && root.phraseTips.length > 0)
            return root.phraseTips;
        return root.sleepTips;
    }

    function translateTip(tip) {
        if (root.phraseLanguage === "system") {
            const t = I18n.trFor("sleepTime", tip, "tips");
            return t !== "" ? t : tip;
        }
        return tip;
    }

    function phraseFilePath(lang) {
        const dir = pluginService ? pluginService.getPluginPath(root.statePluginId) : "";
        if (!dir)
            return "";
        return dir + "/translations/" + lang + ".json";
    }

    function phraseLoadCandidate() {
        if (root.phraseCandidateIndex >= root.phraseCandidates.length) {
            console.warn("[sleep-time] no phrase translations found for", root.phraseLanguage);
            return;
        }
        const path = root.phraseFilePath(root.phraseCandidates[root.phraseCandidateIndex]);
        if (path === "") {
            root.phraseNextCandidate();
            return;
        }
        // Setting the same path twice does not re-emit loaded — re-parse the
        // cached text instead so re-selecting a language still works
        if (phraseFile.path === path)
            root.phraseParse();
        else
            phraseFile.path = path;
    }

    function phraseParse() {
        let ok = false;
        try {
            const content = phraseFile.text().trim();
            if (content) {
                const table = JSON.parse(content);
                const tips = [];
                // Walk the canonical tip keys only — the tips section
                // also carries UI strings that must not surface as quotes
                for (let i = 0; i < root.sleepTips.length; i++) {
                    const t = table && table.tips ? table.tips[root.sleepTips[i]] : "";
                    if (t && t !== "")
                        tips.push(t);
                }
                if (tips.length > 0) {
                    root.phraseTips = tips;
                    ok = true;
                    console.info("[sleep-time] phrases loaded from", phraseFile.path, "count=", tips.length);
                }
            }
        } catch (e) {
            console.warn("[sleep-time] bad phrase translations", phraseFile.path, e.message);
        }
        if (!ok)
            root.phraseNextCandidate();
    }

    function phraseNextCandidate() {
        root.phraseCandidateIndex++;
        root.phraseLoadCandidate();
    }

    FileView {
        id: phraseFile
        watchChanges: false
        blockLoading: true
        printErrors: false
        onLoaded: root.phraseParse()
        onLoadFailed: (error) => root.phraseNextCandidate()
    }

    function loadPhrases() {
        root.phraseTips = [];
        root.phraseCandidateIndex = 0;
        if (!pluginService || root.phraseLanguage === "system")
            return;
        root.phraseCandidates = [root.phraseLanguage, "en"];
        root.phraseLoadCandidate();
    }

    // ── Shared cross-instance state ─────────────────────────────────
    PluginGlobalVar {
        id: gSessionActive
        varName: "sessionActive"
        defaultValue: false
    }

    PluginGlobalVar {
        id: gSessionStartAtMs
        varName: "sessionStartAtMs"
        defaultValue: 0
    }

    PluginGlobalVar {
        id: gSessionEndAtMs
        varName: "sessionEndAtMs"
        defaultValue: 0
    }

    PluginGlobalVar {
        id: gSnoozeUntilMs
        varName: "snoozeUntilMs"
        defaultValue: 0
    }

    PluginGlobalVar {
        id: gOverlayVisible
        varName: "overlayVisible"
        defaultValue: false
    }

    PluginGlobalVar {
        id: gIsManual
        varName: "isManual"
        defaultValue: false
    }

    PluginGlobalVar {
        id: gOwnerId
        varName: "ownerId"
        defaultValue: ""
    }

    property string instanceId: Math.random().toString(36).substring(2)
    readonly property string statePluginId: "sleepTime"

    // ── State housekeeping ──────────────────────────────────────────
    // dismissed-, extended-day-, extended-session- and reminder- markers are
    // only ever read during their own window/day, so older ones are dead
    // weight. nights- counters live as long as the stats look back.
    readonly property int markerRetentionDays: 7
    readonly property int statsRetentionDays: 400
    readonly property var markerPrefixes: ["dismissed", "extended-day", "extended-session", "reminder"]

    // ── Clock display ───────────────────────────────────────────────
    property bool is12Hour: root.computeIs12Hour()

    function computeIs12Hour() {
        if (root.hourFormat === "12") return true;
        if (root.hourFormat === "24") return false;
        try {
            // 12-hour locales end their short time format with an AM/PM
            // designator; a bare "AP" probe returns a designator even for
            // 24-hour locales, so test the formatted time instead
            const probe = new Date();
            probe.setHours(15, 0, 0, 0);
            const shortTime = probe.toLocaleTimeString(Qt.locale(), Locale.ShortFormat);
            return /[APap]\.?\s?[Mm]\.?$/.test(shortTime.trim());
        } catch (e) {
            return false;
        }
    }


    function pad2(n) {
        return n < 10 ? "0" + n : "" + n;
    }

    function formatMinutes(minOfDay) {
        const h24 = Math.floor(minOfDay / 60) % 24;
        const m = minOfDay % 60;
        if (!root.is12Hour)
            return root.pad2(h24) + ":" + root.pad2(m);
        return ((h24 + 11) % 12 + 1) + ":" + root.pad2(m) + " " + (h24 >= 12 ? "PM" : "AM");
    }

    property string startTimeText: root.formatMinutes(root.startTimeMinutes)
    property string endTimeText: root.formatMinutes(root.endTimeMinutes)
    property string windowText: root.startTimeText + " – " + root.endTimeText

    function formattedSessionEnd() {
        if (!gSessionActive.value || gSessionEndAtMs.value <= 0)
            return root.endTimeText;
        const end = new Date(gSessionEndAtMs.value);
        return root.formatMinutes(end.getHours() * 60 + end.getMinutes());
    }

    // ── Schedule math ───────────────────────────────────────────────
    function inWindow(nowMinute) {
        const s = root.startTimeMinutes;
        const e = root.endTimeMinutes;
        if (s === e)
            return false;
        if (e > s)
            return nowMinute >= s && nowMinute < e;
        return nowMinute >= s || nowMinute < e;
    }

    function minutesUntilEnd(nowMinute) {
        const e = root.endTimeMinutes;
        let diff = e - nowMinute;
        if (diff <= 0)
            diff += 1440;
        return diff;
    }

    function sessionDayEnabled(now, nowMinute) {
        const s = root.startTimeMinutes;
        const e = root.endTimeMinutes;
        let sessionDay;
        if (e > s) {
            sessionDay = now.getDay();
        } else {
            sessionDay = nowMinute >= s ? now.getDay() : (now.getDay() + 6) % 7;
        }
        return root.activeDaysList.includes(sessionDay);
    }

    // Day key of the window now belongs to (overnight windows belong to the
    // day they started) — used for the once-per-window dismissal marker
    function windowStartDayKey(now, nowMinute) {
        const s = root.startTimeMinutes;
        const e = root.endTimeMinutes;
        let day = now;
        if (e <= s && nowMinute < s)
            day = new Date(now.getTime() - 86400000);
        return root.formatDateKey(day);
    }

    // Ending the session early dismisses the current window: the tick must
    // not auto-start it again a minute later.
    function windowDismissed(now, nowMinute) {
        if (!pluginService)
            return false;
        return pluginService.loadPluginState(root.statePluginId,
            "dismissed-" + root.windowStartDayKey(now, nowMinute), false);
    }

    // Prune once per load: read the plugin's own state file to learn which
    // markers exist (PluginService only offers load/save/remove by key) and
    // drop the expired ones. Loading any key first pulls the whole file into
    // PluginService's cache — removePluginStateKey is a no-op while it is empty.
    FileView {
        id: stateFile
        watchChanges: false
        blockLoading: true
        printErrors: false
        onLoaded: root.pruneState(stateFile.text())
        onLoadFailed: (error) => {
            // Fresh install: no state file yet, nothing to prune.
        }
    }

    function scheduleStatePrune() {
        if (!pluginService)
            return;
        const path = pluginService.getPluginStatePath(root.statePluginId);
        if (path === "" || stateFile.path === path)
            return;
        pluginService.loadPluginState(root.statePluginId, "", null);
        stateFile.path = path;
    }

    function pruneState(json) {
        let state;
        try {
            state = JSON.parse(json);
        } catch (e) {
            console.warn("[sleep-time] unreadable state file", e.message);
            return;
        }
        if (!state || typeof state !== "object")
            return;
        const now = Date.now();
        for (const key of Object.keys(state)) {
            const match = /^(.+?)-(\d{4})-(\d{2})-(\d{2})/.exec(key);
            if (!match)
                continue;
            const prefix = match[1];
            const isMarker = root.markerPrefixes.indexOf(prefix) !== -1;
            const isStats = prefix === "nights";
            if (!isMarker && !isStats)
                continue;
            const day = new Date(Number(match[2]), Number(match[3]) - 1, Number(match[4])).getTime();
            const retention = isStats ? root.statsRetentionDays : root.markerRetentionDays;
            if (now - day > retention * 86400000)
                pluginService.removePluginStateKey(root.statePluginId, key);
        }
    }

    function nextWindowMinutesUntil(now, nowMinute) {
        const s = root.startTimeMinutes;
        for (let offset = 0; offset <= 7; offset++) {
            const day = (now.getDay() + offset) % 7;
            if (!root.activeDaysList.includes(day))
                continue;
            if (offset === 0 && nowMinute >= s)
                continue;
            const until = s - nowMinute + offset * 1440;
            if (until > 0)
                return until;
        }
        return -1;
    }

    function daysSummary() {
        if (root.activeDaysList.length === 7)
            return I18n.trFor("sleepTime", "Every day");
        const order = [1, 2, 3, 4, 5, 6, 0];
        const names = {
            1: I18n.trFor("sleepTime", "Mon"),
            2: I18n.trFor("sleepTime", "Tue"),
            3: I18n.trFor("sleepTime", "Wed"),
            4: I18n.trFor("sleepTime", "Thu"),
            5: I18n.trFor("sleepTime", "Fri"),
            6: I18n.trFor("sleepTime", "Sat"),
            0: I18n.trFor("sleepTime", "Sun")
        };
        return order.filter(d => root.activeDaysList.includes(d)).map(d => names[d]).join(", ");
    }

    function formatDuration(mins) {
        if (mins < 60)
            return mins + " " + I18n.trFor("sleepTime", "min");
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        let out = h + " " + I18n.trFor("sleepTime", "hour");
        if (m > 0)
            out += " " + m + " " + I18n.trFor("sleepTime", "min");
        return out;
    }

    function formatDateKey(date) {
        const year = date.getFullYear();
        const month = (date.getMonth() + 1).toString().padStart(2, "0");
        const day = date.getDate().toString().padStart(2, "0");
        return year + "-" + month + "-" + day;
    }

    // ── Lifecycle ───────────────────────────────────────────────────
    property bool sessionLocked: false
    property real bootSuppressUntil: 0
    property int uiTickCounter: 0

    Component.onCompleted: {
        // PluginComponent's own onCompleted loads pluginData — QML runs both
        // handlers, so no explicit load is needed here.
        root.bootSuppressUntil = Date.now() + 20000;
        bootSuppressTimer.restart();
        root.rearmTimers();
        root.refreshExtensionUsedToday();
        root.scheduleStatePrune();
        root.loadPhrases();
        if (!gOwnerId.value)
            gOwnerId.set(root.instanceId);
    }

    Component.onDestruction: {
        // Release ownership immediately so a surviving instance takes over.
        if (gOwnerId.value === root.instanceId)
            gOwnerId.set("");
    }

    onPluginServiceChanged: {
        if (!pluginService)
            return;
        // The base onPluginServiceChanged reloads pluginData; these depend on
        // the service being present.
        root.refreshExtensionUsedToday();
        root.scheduleStatePrune();
        root.loadPhrases();
        if (!gOwnerId.value)
            gOwnerId.set(root.instanceId);
    }

    // Engine clock: minute precision except while an extension is running
    // (the only place a m:ss countdown is shown). Session end and snooze
    // expiry are driven by one-shot wall-clock-rearmed timers instead of a
    // permanent 1 s tick, which would re-evaluate bindings on every
    // fullscreen overlay all night.
    // SystemClock has no ticked signal here; `date` is notified per tick.
    SystemClock {
        precision: gSnoozeUntilMs.value > 0 ? SystemClock.Seconds : SystemClock.Minutes
        onDateChanged: root.tick()
    }

    // One-shot timers for exact session end and snooze expiry. QML timers do
    // not advance across suspend, so they are rearmed from wall clock on
    // resume and on every state change; the minute tick re-checks both as a
    // safety net.
    Timer {
        id: sessionEndTimer
        repeat: false
        onTriggered: {
            if (gSessionActive.value && Date.now() >= gSessionEndAtMs.value)
                root.endSession(true);
        }
    }

    Timer {
        id: snoozeExpiryTimer
        repeat: false
        onTriggered: {
            if (gSnoozeUntilMs.value > 0 && Date.now() >= gSnoozeUntilMs.value) {
                gSnoozeUntilMs.set(0);
                root.updateOverlayState();
            }
        }
    }

    function rearmTimers() {
        const nowMs = Date.now();
        if (gSessionActive.value && gSessionEndAtMs.value > nowMs) {
            sessionEndTimer.interval = Math.min(gSessionEndAtMs.value - nowMs, 2147483000);
            sessionEndTimer.restart();
        } else {
            sessionEndTimer.stop();
        }
        if (gSnoozeUntilMs.value > nowMs) {
            snoozeExpiryTimer.interval = Math.min(gSnoozeUntilMs.value - nowMs, 2147483000);
            snoozeExpiryTimer.restart();
        } else {
            snoozeExpiryTimer.stop();
        }
    }

    // One-shot just after boot suppression ends: with minute ticks the
    // overlay would otherwise wait for the next minute boundary.
    Timer {
        id: bootSuppressTimer
        interval: 21000
        repeat: false
        onTriggered: root.updateOverlayState()
    }

    onSessionLockedChanged: root.updateOverlayState()

    Connections {
        target: SessionService
        ignoreUnknownSignals: true
        function onSessionLocked() {
            root.sessionLocked = true;
            root.updateOverlayState();
        }
        function onSessionUnlocked() {
            root.sessionLocked = false;
            root.updateOverlayState();
        }
        function onSessionResumed() {
            // QML timers do not advance across suspend — re-arm from wall
            // clock so an expired session/snooze resolves right away
            root.rearmTimers();
            if (!SessionService.locked && !SettingsData.lockBeforeSuspend) {
                root.sessionLocked = false;
                root.updateOverlayState();
            }
        }
    }

    // ── Engine tick (owner instance only) ───────────────────────────
    function tick() {
        const nowMs = Date.now();

        // Refresh time-dependent UI (pill text, snooze countdown, progress)
        // on every instance — not just the owner.
        root.uiTickCounter = (root.uiTickCounter + 1) % 100000;

        if (!gOwnerId.value) {
            gOwnerId.set(root.instanceId);
        }

        if (gOwnerId.value !== root.instanceId)
            return;

        const now = new Date();
        const nowMinute = now.getHours() * 60 + now.getMinutes();
        const booting = nowMs < root.bootSuppressUntil;

        // Scheduled session start (skipped in the final minute before end,
        // and while the user has dismissed this window by ending early)
        if (!gSessionActive.value
                && root.inWindow(nowMinute)
                && root.sessionDayEnabled(now, nowMinute)
                && root.minutesUntilEnd(nowMinute) >= 2
                && !root.windowDismissed(now, nowMinute)) {
            root.startSession(false, booting);
        }

        // Natural end
        if (gSessionActive.value && nowMs >= gSessionEndAtMs.value) {
            root.endSession(true);
        }

        // Snooze expiry — overlay returns
        if (gSessionActive.value && gSnoozeUntilMs.value > 0 && nowMs >= gSnoozeUntilMs.value) {
            gSnoozeUntilMs.set(0);
        }

        root.checkPreBedReminder(now, nowMinute, nowMs);
        root.refreshExtensionUsedToday();
        root.updateOverlayState();
    }

    function updateOverlayState() {
        const want = root.fullscreenOverlayEnabled
            && gSessionActive.value
            && gSnoozeUntilMs.value === 0
            && Date.now() >= root.bootSuppressUntil
            && !root.sessionLocked;
        if (gOverlayVisible.value !== want) {
            gOverlayVisible.set(want);
            // Pause media whenever the overlay appears — not only at session
            // start, but also when it returns after an extension ends.
            if (want && root.pauseMedia)
                root.pauseMediaPlayers();
        }
    }

    function startSession(manual, suppressFeedback) {
        const nowMs = Date.now();
        const now = new Date();
        const nowMinute = now.getHours() * 60 + now.getMinutes();
        gSessionStartAtMs.set(nowMs);
        gSessionEndAtMs.set(nowMs + root.minutesUntilEnd(nowMinute) * 60000);
        gSnoozeUntilMs.set(0);
        gIsManual.set(manual ?? false);
        // Do not steal ownership: the engine owner stays put, all instances
        // share state through the PluginGlobalVars.
        if (!gOwnerId.value)
            gOwnerId.set(root.instanceId);
        gSessionActive.set(true);
        root.updateOverlayState();
        root.rearmTimers();

        if (root.autoSetDND)
            SessionData.setDoNotDisturb(true);
        if (root.pauseMedia)
            root.pauseMediaPlayers();
        if (!(suppressFeedback ?? false)) {
            root.playTimerSound();
            root.notifyStart();
        }
        console.info("[sleep-time] session started", "manual=", manual, "until=", new Date(gSessionEndAtMs.value).toLocaleTimeString());
    }

    function endSession(natural) {
        if (!gSessionActive.value)
            return;
        if (root.autoSetDND)
            SessionData.setDoNotDisturb(false);
        // Early end inside the window dismisses it — the next tick would
        // otherwise auto-start the session again within a minute
        if (!natural && pluginService) {
            const now = new Date();
            const nowMinute = now.getHours() * 60 + now.getMinutes();
            if (root.inWindow(nowMinute)) {
                pluginService.savePluginState(root.statePluginId,
                    "dismissed-" + root.windowStartDayKey(now, nowMinute), true);
                console.info("[sleep-time] window dismissed; auto-start paused until the next window");
            }
        }
        gSessionActive.set(false);
        gSnoozeUntilMs.set(0);
        gOverlayVisible.set(false);
        if (natural) {
            root.logNight();
            root.playTimerSound();
            if (root.notifyOnStartEnd && !SessionData.doNotDisturb)
                root.sendNotification(I18n.trFor("sleepTime", "Sleep Time"), I18n.trFor("sleepTime", "Good morning — sleep session complete."));
        }
        console.info("[sleep-time] session ended", "natural=", natural);
        root.rearmTimers();
    }

    function stopSession() {
        root.endSession(false);
    }

    // ── Awake-time extension (formerly snooze) ─────────────────────
    // Extending hides the overlay for N minutes. It is allowed at most once
    // per calendar day and once per sleep session; the markers are persisted
    // in the plugin state file, so a DMS restart or reboot does not reset
    // them. The session marker also blocks a second try after midnight
    // within the same night.
    function isExtensionUsedToday() {
        if (!pluginService)
            return true; // no persistence available → block instead of bypass
        if (pluginService.loadPluginState(root.statePluginId, "extended-day-" + root.formatDateKey(new Date()), false))
            return true;
        if (gSessionActive.value && gSessionStartAtMs.value > 0
                && pluginService.loadPluginState(root.statePluginId, "extended-session-" + root.formatDateKey(new Date(gSessionStartAtMs.value)), false))
            return true;
        return false;
    }

    // Plain bool, refreshed imperatively (every tick and right after an
    // extension): reading the plugin state inside a QML binding triggers a
    // binding-loop warning, so the overlay binds this property instead.
    property bool extensionUsedToday: false

    function refreshExtensionUsedToday() {
        root.extensionUsedToday = root.isExtensionUsedToday();
    }

    function extendSession(minutes) {
        if (!gSessionActive.value || !root.allowSnooze)
            return false;
        if (root.isExtensionUsedToday())
            return false;
        const mins = root.toIntSetting(minutes, root.snoozeMinutes, 1, 240);
        pluginService.savePluginState(root.statePluginId, "extended-day-" + root.formatDateKey(new Date()), true);
        if (gSessionStartAtMs.value > 0)
            pluginService.savePluginState(root.statePluginId, "extended-session-" + root.formatDateKey(new Date(gSessionStartAtMs.value)), true);
        gSnoozeUntilMs.set(Date.now() + mins * 60000);
        root.extensionUsedToday = true;
        root.updateOverlayState();
        root.rearmTimers();
        console.info("[sleep-time] awake time extended by", mins, "minutes (once per day)");
        return true;
    }

    function cancelSnooze() {
        if (gSnoozeUntilMs.value === 0)
            return;
        gSnoozeUntilMs.set(0);
        root.updateOverlayState();
        root.rearmTimers();
    }

    // ── Pre-bed reminder ────────────────────────────────────────────
    function checkPreBedReminder(now, nowMinute, nowMs) {
        if (!root.enablePreBedReminder || gSessionActive.value || !pluginService)
            return;
        const s = root.startTimeMinutes;
        if (s === root.endTimeMinutes)
            return;
        let untilStart = s - nowMinute;
        let dayOffset = 0;
        if (untilStart <= 0) {
            untilStart += 1440;
            dayOffset = 1;
        }
        if (untilStart !== root.preBedReminderMinutes)
            return;
        const startDay = (now.getDay() + dayOffset) % 7;
        if (!root.activeDaysList.includes(startDay))
            return;
        const startDateKey = root.formatDateKey(new Date(nowMs + untilStart * 60000));
        const stateKey = "reminder-" + startDateKey + "-" + s;
        if (pluginService.loadPluginState(root.statePluginId, stateKey, false))
            return;
        pluginService.savePluginState(root.statePluginId, stateKey, true);
        if (!SessionData.doNotDisturb)
            root.sendNotification(I18n.trFor("sleepTime", "Sleep Time"), I18n.trFor("sleepTime", "Sleep mode starts at %1").arg(root.startTimeText));
    }

    // ── Notifications / sounds / media ──────────────────────────────
    function sendNotification(title, body) {
        Quickshell.execDetached(["dms", "notify", title, body]);
    }

    function notifyStart() {
        if (!root.notifyOnStartEnd || SessionData.doNotDisturb)
            return;
        root.sendNotification(I18n.trFor("sleepTime", "Sleep Time"), I18n.trFor("sleepTime", "Sleep mode active until %1").arg(root.formattedSessionEnd()));
    }

    function playTimerSound() {
        if (!root.soundsEnabled)
            return;
        // DMS built-in — no external players or sound-theme files needed
        AudioService.playNormalNotificationSound();
    }

    function pauseMediaPlayers() {
        let paused = 0;
        const players = (typeof MprisController !== "undefined" && MprisController) ? (MprisController.availablePlayers || []) : [];
        for (let i = 0; i < players.length; i++) {
            const player = players[i];
            if (player && player.isPlaying && player.canPause) {
                player.pause();
                paused++;
            }
        }
        if (paused > 0)
            console.info("[sleep-time] paused", paused, "media player(s) for the sleep session");
    }

    // ── Night statistics ────────────────────────────────────────────
    function logNight() {
        if (!pluginService)
            return;
        const key = "nights-" + root.formatDateKey(new Date(gSessionEndAtMs.value));
        const count = (pluginService.loadPluginState(root.statePluginId, key, 0) || 0) + 1;
        pluginService.savePluginState(root.statePluginId, key, count);
    }

    // ── Pill state (refreshed every second via uiTickCounter) ───────
    readonly property bool isSnoozed: gSessionActive.value && gSnoozeUntilMs.value > 0

    function formatSnoozeRemaining() {
        const remainMs = gSnoozeUntilMs.value - Date.now();
        if (remainMs <= 0)
            return "0:00";
        const totalSec = Math.ceil(remainMs / 1000);
        return Math.floor(totalSec / 60) + ":" + root.pad2(totalSec % 60);
    }

    readonly property string pillText: {
        root.uiTickCounter;
        if (gSessionActive.value && gSnoozeUntilMs.value > 0)
            return root.formatSnoozeRemaining();
        if (gSessionActive.value)
            return root.formattedSessionEnd();
        return root.windowText;
    }

    readonly property string pillIcon: {
        if (gSessionActive.value && gSnoozeUntilMs.value > 0)
            return "snooze";
        if (gSessionActive.value)
            return "bedtime";
        return "bedtime";
    }

    readonly property color pillColor: {
        if (gSessionActive.value && gSnoozeUntilMs.value > 0)
            return Theme.warning;
        if (gSessionActive.value)
            return Theme.primary;
        return Theme.widgetIconColor;
    }

    // Session progress (0..1 remaining), refreshed per second
    readonly property real sessionProgressRemaining: {
        root.uiTickCounter;
        const start = gSessionStartAtMs.value;
        const end = gSessionEndAtMs.value;
        if (end <= start)
            return 0;
        return Math.max(0, Math.min(1, (end - Date.now()) / (end - start)));
    }

    // ── IPC ─────────────────────────────────────────────────────────
    IpcHandler {
        target: "sleepTime"

        function status(): string {
            let s;
            if (gSessionActive.value && gSnoozeUntilMs.value > 0)
                s = "snoozed; overlay returns at " + new Date(gSnoozeUntilMs.value).toLocaleTimeString(Qt.locale(), Locale.ShortFormat);
            else if (gSessionActive.value)
                s = "active until " + root.formattedSessionEnd();
            else
                s = "idle; window " + root.windowText;
            return s + (root.isExtensionUsedToday() ? "; awake time already extended today" : "");
        }

        function start(): string {
            if (gSessionActive.value)
                return "SLEEP_SESSION_ALREADY_ACTIVE";
            root.startSession(true, false);
            return "SLEEP_SESSION_STARTED_UNTIL_" + root.formattedSessionEnd();
        }

        function stop(): string {
            if (!gSessionActive.value)
                return "SLEEP_NO_SESSION";
            root.endSession(false);
            return "SLEEP_SESSION_STOPPED";
        }

        function snooze(): string {
            if (!gSessionActive.value)
                return "SLEEP_NO_SESSION";
            if (root.isExtensionUsedToday())
                return "SLEEP_ALREADY_EXTENDED_TODAY";
            if (!root.extendSession(root.snoozeMinutes))
                return "SLEEP_SNOOZE_UNAVAILABLE";
            return "SLEEP_SNOOZED_" + root.snoozeMinutes + "M";
        }

        function toggle(): string {
            if (gSessionActive.value) {
                root.endSession(false);
                return "SLEEP_SESSION_STOPPED";
            }
            root.startSession(true, false);
            return "SLEEP_SESSION_STARTED";
        }
    }

    // ── Bar pills ───────────────────────────────────────────────────
    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingXS

            DCommon.DIcon {
                name: root.pillIcon
                size: Theme.barIconSize(root.barThickness)
                color: root.pillColor
                anchors.verticalCenter: parent.verticalCenter
            }

            StyledText {
                text: root.pillText
                font.pixelSize: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale)
                font.weight: Font.Medium
                color: gSessionActive.value ? root.pillColor : Theme.surfaceVariantText
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingXS

            DCommon.DIcon {
                name: root.pillIcon
                size: Theme.barIconSize(root.barThickness)
                color: root.pillColor
                anchors.horizontalCenter: parent.horizontalCenter
            }

            StyledText {
                text: root.pillText
                font.pixelSize: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale)
                font.weight: Font.Medium
                color: gSessionActive.value ? root.pillColor : Theme.surfaceVariantText
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    // ── Popout ──────────────────────────────────────────────────────
    readonly property string popoutStatusText: {
        root.uiTickCounter;
        if (gSessionActive.value && gSnoozeUntilMs.value > 0)
            return I18n.trFor("sleepTime", "Overlay returns in %1").arg(root.formatSnoozeRemaining());
        if (gSessionActive.value)
            return I18n.trFor("sleepTime", "Sleep mode active until %1").arg(root.formattedSessionEnd());
        const until = root.nextWindowMinutesUntil(new Date(), new Date().getHours() * 60 + new Date().getMinutes());
        if (until > 0)
            return I18n.trFor("sleepTime", "Next window starts at %1").arg(root.startTimeText)
                + " (" + I18n.trFor("sleepTime", "in %1").arg(root.formatDuration(until)) + ")";
        return I18n.trFor("sleepTime", "Next window starts at %1").arg(root.startTimeText);
    }

    popoutContent: Component {
        PopoutComponent {
            id: popout

            headerText: I18n.trFor("sleepTime", "Sleep Time")
            detailsText: root.popoutStatusText
            showCloseButton: true

            Column {
                width: parent.width
                spacing: Theme.spacingM

                Item {
                    width: parent.width
                    height: Theme.fontSizeDisplay * 5

                    Rectangle {
                        width: Theme.fontSizeDisplay * 5
                        height: Theme.fontSizeDisplay * 5
                        radius: width / 2
                        anchors.centerIn: parent
                        color: "transparent"
                        border.width: Theme.spacingS
                        border.color: Qt.rgba(root.pillColor.r, root.pillColor.g, root.pillColor.b, 0.2)

                        Canvas {
                            id: progressCanvas
                            width: parent.width - Theme.spacingL * 2
                            height: parent.height - Theme.spacingL * 2
                            anchors.centerIn: parent

                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                ctx.lineWidth = Theme.spacingS;
                                ctx.strokeStyle = root.pillColor;
                                ctx.beginPath();
                                const centerX = width / 2;
                                const centerY = height / 2;
                                const radius = (width - Theme.spacingS) / 2;
                                const startAngle = -Math.PI / 2;
                                const progress = gSessionActive.value ? root.sessionProgressRemaining : 1;
                                const endAngle = startAngle + (2 * Math.PI * progress);
                                ctx.arc(centerX, centerY, radius, startAngle, endAngle, false);
                                ctx.stroke();
                            }

                            Connections {
                                target: root
                                ignoreUnknownSignals: true
                                function onUiTickCounterChanged() {
                                    progressCanvas.requestPaint();
                                }
                                function onPillColorChanged() {
                                    progressCanvas.requestPaint();
                                }
                            }
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: Theme.spacingXS

                            DCommon.DIcon {
                                name: root.pillIcon
                                size: Theme.iconSizeLarge + Theme.spacingM
                                color: root.pillColor
                                anchors.horizontalCenter: parent.horizontalCenter
                            }

                            StyledText {
                                text: {
                                    root.uiTickCounter;
                                    if (gSessionActive.value && gSnoozeUntilMs.value > 0)
                                        return root.formatSnoozeRemaining();
                                    if (gSessionActive.value)
                                        return root.formattedSessionEnd();
                                    return root.windowText;
                                }
                                font.pixelSize: Theme.fontSizeXLarge
                                font.weight: Font.Bold
                                color: root.pillColor
                                anchors.horizontalCenter: parent.horizontalCenter
                            }

                            StyledText {
                                text: {
                                    if (gSessionActive.value && gSnoozeUntilMs.value > 0)
                                        return I18n.trFor("sleepTime", "Snoozed");
                                    if (gSessionActive.value)
                                        return I18n.trFor("sleepTime", "Sleep mode active");
                                    return root.daysSummary();
                                }
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                        }
                    }
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Theme.spacingS
                    width: parent.width

                    DCommon.DButton {
                        visible: !gSessionActive.value
                        width: parent.width
                        text: I18n.trFor("sleepTime", "Start now")
                        iconName: "bedtime"
                        onClicked: {
                            if (!gSessionActive.value)
                                root.startSession(true, false);
                        }
                    }

                    // Bringing the overlay back early is always allowed; it
                    // is not an extension of awake time. Extending awake time
                    // is only possible from the overlay's hold-to-confirm
                    // picker — there is deliberately no instant path here.
                    DCommon.DButton {
                        visible: gSessionActive.value && root.isSnoozed
                        width: (parent.width - parent.spacing) / 2
                        text: I18n.trFor("sleepTime", "Return now")
                        iconName: "snooze"
                        backgroundColor: Theme.primary
                        textColor: Theme.primaryText
                        onClicked: root.cancelSnooze()
                    }

                    DCommon.DButton {
                        visible: gSessionActive.value
                        width: (gSessionActive.value && root.isSnoozed) ? (parent.width - parent.spacing) / 2 : parent.width
                        text: I18n.trFor("sleepTime", "End session")
                        iconName: "stop_circle"
                        backgroundColor: Theme.withAlpha(Theme.error, 0.15)
                        textColor: Theme.error
                        onClicked: root.stopSession()
                    }
                }

                StyledRect {
                    width: parent.width
                    height: windowColumn.implicitHeight + Theme.spacingM * 2
                    radius: Theme.cornerRadius
                    color: Theme.surfaceContainerHigh

                    Column {
                        id: windowColumn
                        anchors.fill: parent
                        anchors.margins: Theme.spacingM
                        spacing: Theme.spacingXS

                        Row {
                            spacing: Theme.spacingM

                            DCommon.DIcon {
                                name: "schedule"
                                size: Theme.iconSize
                                color: Theme.primary
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            StyledText {
                                text: root.windowText
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Font.Medium
                                color: Theme.surfaceText
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        StyledText {
                            text: root.daysSummary() + " · " + I18n.trFor("sleepTime", "Extend once a day")
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                            leftPadding: Theme.iconSize + Theme.spacingM
                        }
                    }
                }
            }
        }
    }

    // ── Fullscreen overlay (owner instance only) ────────────────────
    Loader {
        active: root.instanceId === gOwnerId.value
        sourceComponent: SleepTimeOverlay {
            pluginRoot: root
            isOpen: gOverlayVisible.value
        }
    }
}
