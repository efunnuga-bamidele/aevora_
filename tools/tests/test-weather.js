// Aevora Weather (org.aevora.weather, Release twenty-one): the Open-Meteo code in
// contents/code/weather.js, run in node (no Plasma), and the widget's default city.
//  - Every WMO code Open-Meteo reports maps to a Breeze weather icon, night variants where Breeze
//    has them, "weather-none-available" for anything else.
//  - Requests go to Open-Meteo's geocoding and forecast services only (no key), city escaped.
//  - Answers are parsed to five days; bad answers give null; the cache belongs to one city.
//  - The default city is Lagos in main.xml, the settings page and weather.js alike.
// Release twenty-two (the place is usable):
//  - The settings' search asks for five places and lists each as "name, admin1, country".
//  - A picked place's coordinates win over the legacy city; coordinates that are not finite numbers
//    in range are refused (nothing is fetched for them).
//  - A city with ', ; and $() reaches the shell as one quoted argument and runs nothing.
//  - main.xml, the settings page, main.qml and build.sh carry the new place, search, location button,
//    context menu item and QtPositioning assert.
// Usage: node tools/tests/test-weather.js
"use strict";
const fs = require("fs"), os = require("os"), path = require("path"), vm = require("vm");
const { execFileSync } = require("child_process");
const PKG = path.join(__dirname, "../../desktop/shell/runtime/plasmoids/org.aevora.weather/contents");
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
const W = {};
vm.runInNewContext(fs.readFileSync(path.join(PKG, "code/weather.js"), "utf8").replace(/^\.pragma library$/m, ""), W);

// --- WMO code to Breeze icon (day) ---------------------------------------------------------------
const DAY = {
    0: "weather-clear", 1: "weather-few-clouds", 2: "weather-clouds", 3: "weather-overcast",
    45: "weather-fog", 48: "weather-fog",
    51: "weather-showers-scattered", 53: "weather-showers-scattered", 55: "weather-showers-scattered",
    56: "weather-freezing-rain", 57: "weather-freezing-rain",
    61: "weather-showers", 63: "weather-showers", 65: "weather-showers",
    66: "weather-freezing-rain", 67: "weather-freezing-rain",
    71: "weather-snow-scattered", 73: "weather-snow", 75: "weather-snow", 77: "weather-snow-scattered",
    80: "weather-showers-scattered", 81: "weather-showers", 82: "weather-showers",
    85: "weather-snow-scattered", 86: "weather-snow",
    95: "weather-storm", 96: "weather-hail", 99: "weather-hail",
};
const got = {};
for (const c of Object.keys(DAY)) got[c] = W.wmoIcon(Number(c), true);
check("every WMO code Open-Meteo reports maps to its Breeze icon by day", got, DAY);
check("night: clear, few clouds and clouds use the night icons",
      [0, 1, 2].map((c) => W.wmoIcon(c, false)), ["weather-clear-night", "weather-few-clouds-night", "weather-clouds-night"]);
check("night: is_day 0 counts as night, other codes keep their icon",
      [W.wmoIcon(0, 0), W.wmoIcon(61, 0), W.wmoIcon(95, false)], ["weather-clear-night", "weather-showers", "weather-storm"]);
check("a code given as a string maps the same", W.wmoIcon("63", true), "weather-showers");
check("unknown codes fall back to weather-none-available",
      [W.wmoIcon(4, true), W.wmoIcon(100, true), W.wmoIcon(undefined, true)], Array(3).fill("weather-none-available"));
check("each code has a kind (words in main.qml)",
      Object.keys(DAY).filter((c) => W.wmoKind(Number(c)) === "unknown"), []);
check("kinds", [0, 2, 3, 45, 53, 65, 81, 75, 99, 7].map(W.wmoKind),
      ["clear", "partly", "overcast", "fog", "drizzle", "rain", "rain", "snow", "storm", "unknown"]);

// --- Requests ---------------------------------------------------------------------------------
check("geocoding: Open-Meteo's search, the city escaped and trimmed",
      W.geocodeUrl(" São Paulo "), "https://geocoding-api.open-meteo.com/v1/search?name=S%C3%A3o%20Paulo&count=1&language=en&format=json");
const fc = W.forecastUrl(6.45407, 3.39467);
check("forecast: Open-Meteo's forecast, current and five daily values, no key",
      [fc.split("?")[0], /latitude=6\.4541&longitude=3\.3947/.test(fc), /current=temperature_2m,weather_code,is_day/.test(fc),
       /daily=weather_code,temperature_2m_max,temperature_2m_min/.test(fc), /forecast_days=5/.test(fc), /key/i.test(fc)],
      ["https://api.open-meteo.com/v1/forecast", true, true, true, true, false]);

// --- Answers ----------------------------------------------------------------------------------
check("geocoding answer: the first place",
      W.parsePlace(JSON.stringify({ results: [{ name: "Lagos", country: "Nigeria", latitude: 6.45, longitude: 3.39 }, { name: "Lagos", country: "Portugal", latitude: 37.1, longitude: -8.67 }] })),
      { name: "Lagos", country: "Nigeria", lat: 6.45, lon: 3.39 });
check("geocoding answer with no place, or not JSON: null",
      [W.parsePlace("{}"), W.parsePlace(""), W.parsePlace("<html>")], [null, null, null]);
const days = ["2026-12-12", "2026-12-13", "2026-12-14", "2026-12-15", "2026-12-16", "2026-12-17"];
const answer = { current: { temperature_2m: 29.4, weather_code: 2, is_day: 1 },
                 daily: { time: days, weather_code: [2, 61, 3, 95, 0, 1],
                          temperature_2m_max: [31, 30, 32, 29, 33, 34], temperature_2m_min: [24, 23, 25, 22, 24, 25] } };
const f = W.parseForecast(JSON.stringify(answer));
check("forecast answer: now, and five days at most",
      [f.temp, f.code, f.isDay, f.days.length, f.days[1]], [29.4, 2, true, 5, { date: "2026-12-13", code: 61, max: 30, min: 23 }]);
check("forecast answer at night", W.parseForecast(JSON.stringify(Object.assign({}, answer, { current: { temperature_2m: 25, weather_code: 0, is_day: 0 } }))).isDay, false);
check("forecast answer without current values, or not JSON (offline): null",
      [W.parseForecast(JSON.stringify({ daily: answer.daily })), W.parseForecast(""), W.parseForecast("curl: (6)")], [null, null, null]);

// --- The kept result -------------------------------------------------------------------------
const cache = JSON.stringify({ city: "Lagos", name: "Lagos", lat: 6.45, lon: 3.39, fetched: 1, now: { temp: 29, code: 2, isDay: true }, days: [] });
check("the kept result is shown for its own city, whatever the case and spaces", W.readCache(cache, " lagos ").name, "Lagos");
check("the kept result is not shown for another city, nor when empty or broken",
      [W.readCache(cache, "London"), W.readCache("", "Lagos"), W.readCache("{", "Lagos")], [null, null, null]);

// --- The default city ----------------------------------------------------------------------------
const xml = fs.readFileSync(path.join(PKG, "config/main.xml"), "utf8");
const def = (xml.match(/<entry name="city" type="String">\s*<default>([^<]*)<\/default>/) || [])[1];
const page = fs.readFileSync(path.join(PKG, "ui/configWeather.qml"), "utf8");
check("the default city is Lagos in main.xml, weather.js and the settings page's default",
      [def, W.DEFAULT_CITY, (page.match(/cfg_cityDefault: "([^"]*)"/) || [])[1]], ["Lagos", "Lagos", "Lagos"]);
const qml = fs.readFileSync(path.join(PKG, "ui/main.qml"), "utf8");
check("main.qml falls back to the default city and refreshes every 30 minutes",
      [/\|\| Weather\.DEFAULT_CITY/.test(qml), /interval: 30 \* 60 \* 1000/.test(qml)], [true, true]);

// --- Release twenty-two: search, coordinates, quoting ------------------------------------------
check("search: Open-Meteo's geocoding, five places, the text escaped and trimmed",
      W.searchUrl(" New York; $(id) "),
      "https://geocoding-api.open-meteo.com/v1/search?name=New%20York%3B%20%24(id)&count=5&language=en&format=json");
const many = { results: [
    { name: "Lagos", admin1: "Lagos", country: "Nigeria", latitude: 6.45407, longitude: 3.39467 },
    { name: "Lagos", admin1: "New Aquitaine", country: "France", latitude: 43.20886, longitude: -0.22478 },
    { name: "Lagos", country: "Spain", latitude: 36.7948, longitude: -3.43589 },
    { name: "Broken", country: "Nowhere", latitude: "north", longitude: 1 },
    { name: "Lagos", admin1: "Faro District", country: "Portugal", latitude: 37.10202, longitude: -8.67422 },
    { name: "Lagós", admin1: "East Macedonia and Thrace", country: "Greece", latitude: 41.45102, longitude: 26.46067 },
    { name: "Sixth", country: "Too many", latitude: 1, longitude: 1 } ] };
const places = W.parsePlaces(JSON.stringify(many));
check("geocoding answer with several places: up to five, labelled name, admin1, country",
      places.map((p) => p.label),
      ["Lagos, Lagos, Nigeria", "Lagos, New Aquitaine, France", "Lagos, Spain", "Lagos, Faro District, Portugal",
       "Lagós, East Macedonia and Thrace, Greece"]);
check("each place keeps its coordinates as four-decimal text; one without usable ones is left out",
      [places[1].lat, places[1].lon, places.some((p) => p.name === "Broken")], ["43.2089", "-0.2248", false]);
check("geocoding answer with no places, or not JSON: none",
      [W.parsePlaces("{}"), W.parsePlaces(""), W.parsePlaces("<html>"), W.parsePlaces('{"results":"x"}')], [[], [], [], []]);

check("coordinates: finite numbers in range become four-decimal text",
      [W.coord(6.45407, 90), W.coord("-0.12", 180), W.coord(0, 90), W.coord(" 90 ", 90)], ["6.4541", "-0.1200", "0.0000", "90.0000"]);
check("coordinates that are not finite numbers in range are refused",
      [W.coord("abc", 90), W.coord("", 90), W.coord(null, 90), W.coord(undefined, 90), W.coord(NaN, 90),
       W.coord(Infinity, 90), W.coord("1e999", 90), W.coord("6.4; rm -rf ~", 90), W.coord(true, 90),
       W.coord(91, 90), W.coord(-180.5, 180)], Array(11).fill(null));
check("no forecast URL for coordinates that are not numbers (nothing is fetched)",
      [W.forecastUrl("abc", 3.39), W.forecastUrl(6.45, "$(id)"), W.forecastUrl("", "")], ["", "", ""]);

check("a picked place's coordinates are preferred over the city",
      W.chooseLocation({ city: "Lagos", latitude: "51.5072", longitude: "-0.1276", locationName: "London, England, United Kingdom" }),
      { kind: "coords", key: "@51.5072,-0.1276", name: "London, England, United Kingdom", lat: "51.5072", lon: "-0.1276" });
check("\"My location\" (no name) still uses the coordinates",
      [W.chooseLocation({ city: "Lagos", latitude: 6.5, longitude: 3.4, locationName: "" }).kind], ["coords"]);
check("coordinates that are not numbers, or only one of them, fall back to the city",
      [W.chooseLocation({ city: "Abuja", latitude: "abc", longitude: "7.4" }),
       W.chooseLocation({ city: " Abuja ", latitude: "9.07", longitude: "" }).key],
      [{ kind: "city", key: "Abuja", name: "Abuja", lat: null, lon: null }, "Abuja"]);
check("no place and no city: the default city", [W.chooseLocation({}).key, W.chooseLocation(undefined).key], ["Lagos", "Lagos"]);
check("the kept result belongs to the picked place's coordinates",
      [W.readCache(JSON.stringify({ city: "@6.4541,3.3947", name: "", now: {}, days: [] }), "@6.4541,3.3947") !== null,
       W.readCache(cache, "@6.4541,3.3947")], [true, null]);

// The shell: run the real command lines in bash, in an empty directory, and see nothing else ran.
const evil = "O'Fallon; $(touch pwned) `touch pwned2` ' ; touch pwned3 #";
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "aevora-weather-test-"));
const sh = (script) => execFileSync("bash", ["-c", script], { cwd: tmp, env: { PATH: process.env.PATH }, encoding: "utf8" });
try {
    check("sq: a city with ', ; and $() comes back from the shell as it was", sh("printf %s " + W.sq(evil)), evil);
    const url = W.geocodeUrl(evil);
    check("the curl command line hands the city's URL to curl as one argument",
          sh('curl() { printf "%s\\n" "$#" "$4"; }; ' + W.curlCommand(url, 7)), `4\n${url}\n`);
    check("and nothing in the city ran", fs.readdirSync(tmp), []);
} finally {
    fs.rmSync(tmp, { recursive: true, force: true });
}

// --- Release twenty-two: the files ----------------------------------------------------------
const entry = (name) => (xml.match(new RegExp(`<entry name="${name}" type="String">\\s*<default>([^<]*)</default>`)) || [])[1];
check("main.xml keeps the place's name and coordinates (empty: none picked) and the legacy city",
      [entry("locationName"), entry("latitude"), entry("longitude"), entry("city")], ["", "", "", "Lagos"]);
check("the settings page has the place's settings, searches with XMLHttpRequest, and lists the results",
      ["cfg_locationName", "cfg_latitude", "cfg_longitude", "cfg_city", "new XMLHttpRequest()", "Weather.searchUrl(q)",
       "Weather.parsePlaces(xhr.responseText)", "modelData.label"].filter((s) => !page.includes(s)), []);
check("\"Use my location\": QtPositioning's GeoClue source, coordinates checked, a message when denied or not found",
      ["import QtPositioning", "PositionSource {", 'name: "geoclue2"', "gps.update(", "Weather.coord(position.coordinate.latitude, 90)",
       "PositionSource.AccessError", "i18n(\"Use my location\")", "The place stays as it was."].filter((s) => !page.includes(s)), []);
check("the location button and a failure change no setting (only a fix or a pick writes cfg_latitude)",
      (page.match(/cfg_latitude = /g) || []).length, 2);
check("main.qml: the place in the header and tooltip, \"Change location…\" opens the settings",
      [/text: root\.placeName;/.test(qml), /wx\.name, temp/.test(qml), /placeName, temp/.test(qml),
       /text: i18n\("Change location…"\)\s*\n\s*icon\.name: "mark-location"\s*\n\s*onTriggered: Plasmoid\.internalAction\("configure"\)\.trigger\(\)/.test(qml)],
      [true, false, true, true]);
check("main.qml: every request is the quoted curl command line, and coordinates go through Weather.forecastUrl",
      [(qml.match(/"curl /g) || []).length, /Weather\.curlCommand\(url, runs\)/.test(qml), /function sq\(/.test(qml),
       /Weather\.chooseLocation\(/.test(qml)], [0, true, false, true]);
const build = fs.readFileSync(path.join(__dirname, "../../desktop/image/build_files/build.sh"), "utf8");
check("build.sh asserts QtPositioning's GeoClue backend and GeoClue",
      ["test -s /usr/lib64/qt6/plugins/position/libqtposition_geoclue2.so", "test -s /usr/lib64/qt6/qml/QtPositioning/qmldir",
       "rpm -q geoclue2"].filter((s) => !build.includes(s)), []);

console.log(`weather: ${fail ? fail + " failed" : "all passed"}`);
process.exit(fail ? 1 : 0);
