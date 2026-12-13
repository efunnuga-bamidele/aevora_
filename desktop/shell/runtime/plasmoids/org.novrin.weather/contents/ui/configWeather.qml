// Novrin Weather settings page: where the weather is for. Right-click the widget > Change location…
// (or Configure Weather). Release twenty-two: a search of Open-Meteo's geocoding service lists up to
// five places, "name, region, country"; picking one keeps its name and coordinates, which the widget
// then uses as they are. "Use my location" asks this computer's location service (GeoClue, through
// QtPositioning) for coordinates; Open-Meteo has no reverse lookup, so that place is "My location".
// The legacy city name stays as the fallback when no place has coordinates.
// The search runs here with QML's XMLHttpRequest (no shell is involved; the text is escaped for the
// URL by Weather.searchUrl). Nothing is saved until Apply or OK.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtPositioning
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import "../code/weather.js" as Weather

KCM.SimpleKCM {
    id: page

    property string cfg_city
    property string cfg_cityDefault: "Lagos"
    property string cfg_locationName
    property string cfg_locationNameDefault: ""
    property string cfg_latitude
    property string cfg_latitudeDefault: ""
    property string cfg_longitude
    property string cfg_longitudeDefault: ""

    readonly property var current: Weather.chooseLocation({ latitude: cfg_latitude, longitude: cfg_longitude,
                                                            locationName: cfg_locationName, city: cfg_city })
    property var results: []
    property string status: ""
    property int searchRun: 0
    property bool locating: false

    // Up to five places for the text; a newer search makes an older answer moot.
    function search(text) {
        const q = String(text).trim();
        searchRun += 1;
        const run = searchRun;
        if (q.length < 2) { results = []; status = ""; return; }
        status = i18n("Searching…");
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE || run !== page.searchRun) return;
            if (xhr.status !== 200) {
                page.results = [];
                page.status = i18n("The search did not answer. Check that this computer is online.");
                return;
            }
            page.results = Weather.parsePlaces(xhr.responseText);
            page.status = page.results.length ? "" : i18n("No place called %1 was found.", q);
        };
        xhr.open("GET", Weather.searchUrl(q));
        xhr.send();
    }

    // A search result's coordinates are already four-decimal text (Weather.parsePlaces).
    function pick(p) {
        cfg_latitude = p.lat;
        cfg_longitude = p.lon;
        cfg_locationName = p.label;
        cfg_city = p.name;
        status = i18n("The weather will be for %1.", p.label);
    }

    function locate() {
        if (!gps.valid) {
            status = i18n("This computer has no location service. Search for a place instead.");
            return;
        }
        locating = true;
        status = i18n("Finding your location…");
        locateTimeout.restart();
        gps.update(30000);
    }
    function gotPosition(position) {
        if (!locating) return;
        const la = position.latitudeValid ? Weather.coord(position.coordinate.latitude, 90) : null;
        const lo = position.longitudeValid ? Weather.coord(position.coordinate.longitude, 180) : null;
        if (la === null || lo === null) return;  // wait for a usable fix, or the timeout
        locating = false;
        locateTimeout.stop();
        cfg_latitude = la;
        cfg_longitude = lo;
        cfg_locationName = "";  // no reverse lookup: shown as "My location"
        status = i18n("The weather will be for your location (%1, %2).", la, lo);
    }
    // Denied or not found: the place stays as it was (nothing above was changed).
    function locateFailed(denied) {
        locating = false;
        locateTimeout.stop();
        status = denied ? i18n("Location access was denied. The place stays as it was.")
                        : i18n("Your location could not be found. The place stays as it was.");
    }

    PositionSource {
        id: gps
        active: false
        name: "geoclue2"
        PluginParameter { name: "desktopId"; value: "org.kde.plasmashell" }
        onPositionChanged: page.gotPosition(position)
        onSourceErrorChanged: if (page.locating && sourceError !== PositionSource.NoError)
                                  page.locateFailed(sourceError === PositionSource.AccessError)
    }
    // A backstop for an error the source reports twice in a row (its signal fires on changes only).
    Timer { id: locateTimeout; interval: 35000; onTriggered: if (page.locating) page.locateFailed(false) }
    Timer { id: searchDelay; interval: 400; onTriggered: page.search(searchField.text) }

    Kirigami.FormLayout {
        QQC2.Label {
            Kirigami.FormData.label: i18n("Weather for:")
            text: page.current.kind === "coords" ? (page.current.name || i18n("My location")) : page.current.name
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
        }

        QQC2.TextField {
            id: searchField
            Kirigami.FormData.label: i18n("Search:")
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            placeholderText: i18n("A city or town, such as Lagos or London")
            onTextEdited: searchDelay.restart()
            onAccepted: { searchDelay.stop(); page.search(text); }
        }
        ColumnLayout {
            visible: page.results.length > 0
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            spacing: 0
            Repeater {
                model: page.results
                QQC2.ItemDelegate {
                    required property var modelData
                    Layout.fillWidth: true
                    text: modelData.label
                    icon.name: "mark-location"
                    highlighted: page.current.kind === "coords" && page.current.lat === modelData.lat
                                 && page.current.lon === modelData.lon
                    onClicked: page.pick(modelData)
                }
            }
        }

        QQC2.Button {
            text: page.locating ? i18n("Finding your location…") : i18n("Use my location")
            icon.name: "find-location"
            enabled: !page.locating
            onClicked: page.locate()
        }

        QQC2.Label {
            visible: page.status !== ""
            text: page.status
            wrapMode: Text.Wrap
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
        }
        QQC2.Label {
            text: i18n("Places come from Open-Meteo. \"Use my location\" asks this computer's location service; the weather is then fetched from Open-Meteo for those coordinates.")
            wrapMode: Text.Wrap
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            opacity: 0.7
        }
    }
}
