.pragma library
// Aevora Weather (Release twenty-one): the Open-Meteo requests and answers, kept out of the QML so
// tools/tests/test-weather.js can run them in node. Open-Meteo is free and needs no key; nothing
// else is contacted.

var FORECAST = "https://api.open-meteo.com/v1/forecast";
var GEOCODE = "https://geocoding-api.open-meteo.com/v1/search";
var DEFAULT_CITY = "Lagos";

// The Breeze icon for a WMO weather code (Open-Meteo's weather_code), by day or night.
// Codes: https://open-meteo.com/en/docs (WMO 4677, the subset Open-Meteo reports).
function wmoIcon(code, isDay) {
    var night = isDay === false || isDay === 0;
    switch (Number(code)) {
    case 0: return night ? "weather-clear-night" : "weather-clear";
    case 1: return night ? "weather-few-clouds-night" : "weather-few-clouds";
    case 2: return night ? "weather-clouds-night" : "weather-clouds";
    case 3: return "weather-overcast";
    case 45: case 48: return "weather-fog";
    case 51: case 53: case 55: return "weather-showers-scattered";
    case 56: case 57: case 66: case 67: return "weather-freezing-rain";
    case 61: case 63: case 65: return "weather-showers";
    case 71: case 77: case 85: return "weather-snow-scattered";
    case 73: case 75: case 86: return "weather-snow";
    case 80: return "weather-showers-scattered";
    case 81: case 82: return "weather-showers";
    case 95: return "weather-storm";
    case 96: case 99: return "weather-hail";
    default: return "weather-none-available";
    }
}

// The kind of weather a code stands for; main.qml turns it into a translated word.
function wmoKind(code) {
    var c = Number(code);
    if (c === 0) return "clear";
    if (c === 1 || c === 2) return "partly";
    if (c === 3) return "overcast";
    if (c === 45 || c === 48) return "fog";
    if (c >= 51 && c <= 57) return "drizzle";
    if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82)) return "rain";
    if ((c >= 71 && c <= 77) || c === 85 || c === 86) return "snow";
    if (c >= 95 && c <= 99) return "storm";
    return "unknown";
}

function geocodeUrl(city) {
    return GEOCODE + "?name=" + encodeURIComponent(String(city).trim()) + "&count=1&language=en&format=json";
}

function forecastUrl(lat, lon) {
    return FORECAST + "?latitude=" + Number(lat).toFixed(4) + "&longitude=" + Number(lon).toFixed(4)
        + "&current=temperature_2m,weather_code,is_day"
        + "&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=5";
}

// The first place a geocoding answer names, or null.
function parsePlace(text) {
    var j;
    try { j = JSON.parse(text); } catch (e) { return null; }
    var r = j && j.results && j.results[0];
    if (!r || !isFinite(r.latitude) || !isFinite(r.longitude)) return null;
    return { name: String(r.name || ""), country: String(r.country || ""), lat: r.latitude, lon: r.longitude };
}

// A forecast answer as { temp, code, isDay, days: [{ date, code, max, min }] }, or null.
function parseForecast(text) {
    var j;
    try { j = JSON.parse(text); } catch (e) { return null; }
    var c = j && j.current, d = j && j.daily;
    if (!c || !isFinite(c.temperature_2m) || !d || !d.time) return null;
    var days = [];
    for (var i = 0; i < d.time.length && i < 5; i++) {
        days.push({ date: d.time[i], code: d.weather_code[i],
                    max: d.temperature_2m_max[i], min: d.temperature_2m_min[i] });
    }
    return { temp: c.temperature_2m, code: c.weather_code, isDay: c.is_day !== 0, days: days };
}

// The cache kept in the widget's settings: the place and the last forecast, for this city only.
function readCache(text, city) {
    var j;
    try { j = JSON.parse(text || ""); } catch (e) { return null; }
    if (!j || typeof j !== "object" || !j.now || !j.days) return null;
    if (String(j.city).toLowerCase() !== String(city).trim().toLowerCase()) return null;
    return j;
}
