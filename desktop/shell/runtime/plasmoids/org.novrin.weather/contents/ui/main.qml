// Novrin Weather (Release twenty-one): the temperature and sky now and a five-day row, from the free
// Open-Meteo service (no key). The place is picked in the widget's settings (a search, or the
// computer's own location) and its coordinates used as they are; without one, the legacy city name
// (Lagos by default) is looked up on Open-Meteo's geocoding service. Release twenty-two: the place in
// the header, and "Change location…" in the context menu. Fetched with curl through the executable engine, as the
// other Novrin widgets run their helpers; refreshed every 30 minutes. The last answer is kept in the
// widget's settings and shown, marked as such, while offline.
// The card is the look's own desktop widget glass; every colour inside comes from Kirigami's theme.
// Original Novrin work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import "../code/weather.js" as Weather

PlasmoidItem {
    id: root

    readonly property var loc: Weather.chooseLocation({
        latitude: Plasmoid.configuration.latitude, longitude: Plasmoid.configuration.longitude,
        locationName: Plasmoid.configuration.locationName, city: Plasmoid.configuration.city })
    // The kept result and the requests belong to this key (the city, or "@lat,lon").
    readonly property string city: loc.key || Weather.DEFAULT_CITY
    // The header's name: a picked place's own name ("My location" for the computer's position),
    // else the name the city lookup found.
    readonly property string placeName: loc.kind === "coords" ? (loc.name || i18n("My location"))
        : (wx ? wx.name : loc.name)
    property var wx: Weather.readCache(Plasmoid.configuration.cache, city)
    property bool offline: false
    property bool busy: false
    property int runs: 0
    property var pending: ({})

    Plasmoid.icon: wx ? Weather.wmoIcon(wx.now.code, wx.now.isDay) : "weather-none-available"
    toolTipMainText: wx ? i18nc("place: temperature", "%1: %2", placeName, temp(wx.now.temp)) : i18n("Weather")
    toolTipSubText: offline ? i18n("Offline") : ""
    preferredRepresentation: Plasmoid.formFactor === PlasmaCore.Types.Planar ? fullRepresentation : compactRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.StandardBackground | PlasmaCore.Types.ConfigurableBackground

    function temp(v) { return isFinite(v) ? i18nc("degrees Celsius", "%1°", Math.round(v)) : "–"; }
    function kindText(kind) {
        return { clear: i18n("Clear"), partly: i18n("Partly cloudy"), overcast: i18n("Overcast"), fog: i18n("Fog"),
                 drizzle: i18n("Drizzle"), rain: i18n("Rain"), snow: i18n("Snow"), storm: i18n("Thunderstorm") }[kind]
               || i18n("Unknown");
    }
    function dayName(iso, i) {
        if (i === 0) return i18n("Today");
        const p = String(iso).split("-");
        return Qt.locale().dayName(new Date(p[0], p[1] - 1, p[2]).getDay(), Locale.ShortFormat);
    }

    // The URL reaches the shell only as one single-quoted argument (Weather.sq, in curlCommand);
    // coordinates in it are four-decimal numbers and the city is escaped for the URL.
    function fetch(url, done) {
        runs += 1;
        const source = Weather.curlCommand(url, runs);  // unique per request
        pending[source] = done;
        shell.connectSource(source);
    }
    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source, out) => {
            const done = root.pending[source];
            delete root.pending[source];
            disconnectSource(source);
            if (done) done(out["exit code"] === 0 ? (out["stdout"] || "") : "");
        }
    }

    // A picked place's coordinates are used as they are; a city is looked up unless the cache already
    // has it. Then fetch the forecast. Any failure keeps what is shown and marks it offline; the next
    // refresh tries again.
    function refresh() {
        if (busy) return;
        busy = true;
        const forCity = city;
        const place = loc.kind === "coords" ? { name: loc.name, country: "", lat: loc.lat, lon: loc.lon }
            : wx ? { name: wx.name, country: wx.country, lat: wx.lat, lon: wx.lon } : null;
        if (place) { forecastFor(forCity, place); return; }
        fetch(Weather.geocodeUrl(forCity), text => {
            const found = Weather.parsePlace(text);
            if (!found) { failed(text !== ""); return; }
            forecastFor(forCity, found);
        });
    }
    function forecastFor(forCity, place) {
        const url = Weather.forecastUrl(place.lat, place.lon);
        if (url === "") { failed(true); return; }  // unusable coordinates: nothing is fetched
        fetch(url, text => {
            const f = Weather.parseForecast(text);
            if (forCity !== root.city) return;  // the city was changed meanwhile
            if (!f) { failed(false); return; }
            const fresh = { city: forCity, name: place.name, country: place.country, lat: place.lat, lon: place.lon,
                            fetched: Date.now(), now: { temp: f.temp, code: f.code, isDay: f.isDay }, days: f.days };
            Plasmoid.configuration.cache = JSON.stringify(fresh);
            root.wx = fresh;
            root.offline = false;
            root.busy = false;
        });
    }
    property bool notFound: false
    function failed(answered) { notFound = answered && !wx; offline = !answered; busy = false; }

    // "Change location…" in the widget's context menu opens the settings on the Location page.
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Change location…")
            icon.name: "mark-location"
            onTriggered: Plasmoid.internalAction("configure").trigger()
        }
    ]

    onCityChanged: { wx = Weather.readCache(Plasmoid.configuration.cache, city); notFound = false; busy = false; refresh(); }
    Timer { interval: 30 * 60 * 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }

    compactRepresentation: Kirigami.Icon {
        source: Plasmoid.icon
        active: compactMouse.containsMouse
        MouseArea { id: compactMouse; anchors.fill: parent; hoverEnabled: true; onClicked: root.expanded = !root.expanded }
    }

    fullRepresentation: Item {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 18
        Layout.preferredHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2
        Layout.minimumWidth: Kirigami.Units.gridUnit * 12
        Layout.minimumHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2

        ColumnLayout {
            id: content
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing

            RowLayout {
                Layout.fillWidth: true
                Kirigami.Icon { source: "weather-few-clouds"; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                PlasmaComponents3.Label { text: root.placeName; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                PlasmaComponents3.Label {
                    visible: root.offline && root.wx !== null
                    text: i18nc("shown last weather, time it was fetched", "Offline · %1",
                                Qt.formatTime(new Date(root.wx ? root.wx.fetched : 0), Qt.locale().timeFormat(Locale.ShortFormat)))
                    opacity: 0.6
                }
            }

            // Now: the sky's icon, the temperature in large type, the sky in words.
            RowLayout {
                Layout.fillWidth: true
                visible: root.wx !== null
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Icon { source: Plasmoid.icon; implicitWidth: Kirigami.Units.iconSizes.large; implicitHeight: implicitWidth }
                PlasmaComponents3.Label {
                    text: root.wx ? root.temp(root.wx.now.temp) : ""
                    font.pixelSize: Kirigami.Units.gridUnit * 2
                    font.weight: Font.Light
                    font.features: { "tnum": 1 }
                }
                PlasmaComponents3.Label {
                    text: root.wx ? root.kindText(Weather.wmoKind(root.wx.now.code)) : ""
                    opacity: 0.75
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            // No forecast yet: why.
            PlasmaComponents3.Label {
                visible: root.wx === null
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                opacity: 0.75
                text: root.notFound ? i18n("No place called %1 was found. Choose a place in the widget's settings.", root.placeName)
                    : root.offline ? i18n("Offline. The weather will show once this computer is online.")
                    : i18n("Checking the weather…")
            }

            // The next five days.
            RowLayout {
                Layout.fillWidth: true
                visible: root.wx !== null
                spacing: 0
                Repeater {
                    model: root.wx ? root.wx.days : []
                    ColumnLayout {
                        required property var modelData
                        required property int index
                        // Five equal cells across the card (the content column's width is set by its anchors).
                        Layout.preferredWidth: content.width / 5
                        Layout.maximumWidth: content.width / 5
                        spacing: Kirigami.Units.smallSpacing
                        PlasmaComponents3.Label { text: root.dayName(modelData.date, index); opacity: 0.75; Layout.alignment: Qt.AlignHCenter }
                        Kirigami.Icon { source: Weather.wmoIcon(modelData.code, true); implicitWidth: Kirigami.Units.iconSizes.smallMedium; implicitHeight: implicitWidth; Layout.alignment: Qt.AlignHCenter }
                        // The high, and the low dimmed, in the small font so five fit side by side.
                        Row {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: Kirigami.Units.smallSpacing
                            PlasmaComponents3.Label { text: root.temp(modelData.max); font: Kirigami.Theme.smallFont }
                            PlasmaComponents3.Label { text: root.temp(modelData.min); font: Kirigami.Theme.smallFont; opacity: 0.6 }
                        }
                    }
                }
            }
        }
    }
}
