import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;

(:background)
module MarineKeys {
    const KEY_LAST_LOC      = "lastLoc";
    const KEY_MARINE_CACHE  = "mCache";
    const KEY_WEATHER_CACHE = "wCache";
    const INVALID_VAL       = -9999;
}

(:background)
class MarineSyncService extends System.ServiceDelegate {

    private var _lat as Double = 0.0d;
    private var _lon as Double = 0.0d;
    private var _marineOk as Boolean = false;
    private var _weatherOk as Boolean = false;

    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        _marineOk = false;
        _weatherOk = false;

        try {
            var settings = System.getDeviceSettings();
            if (settings == null || !settings.phoneConnected) {
                Background.exit({ "ok" => false, "off" => true } as Dictionary<Application.PropertyKeyType, Application.PropertyValueType>);
                return;
            }

            if (!resolveTargetCoords()) {
                Background.exit({ "ok" => false, "noloc" => true } as Dictionary<Application.PropertyKeyType, Application.PropertyValueType>);
                return;
            }

            fetchMarine();
        } catch (ex) {
            try {
                Background.exit({ "ok" => false } as Dictionary<Application.PropertyKeyType, Application.PropertyValueType>);
            } catch (ex2) {
            }
        }
    }

    private function resolveTargetCoords() as Boolean {
        try {
            var posInfo = Position.getInfo();
            if (posInfo != null && posInfo.position != null && posInfo.accuracy != Position.QUALITY_NOT_AVAILABLE) {
                var deg = (posInfo.position as Position.Location).toDegrees();
                var lat = deg[0];
                var lon = deg[1];
                if (isValidCoord(lat, lon)) {
                    _lat = lat;
                    _lon = lon;
                    try {
                        Storage.setValue(MarineKeys.KEY_LAST_LOC, [lat, lon] as Array<Storage.ValueType>);
                    } catch (ex2) {
                    }
                    return true;
                }
            }
        } catch (ex) {
        }

        try {
            var stored = Storage.getValue(MarineKeys.KEY_LAST_LOC);
            if (stored != null && (stored instanceof Array)) {
                var arr = stored as Array<Object?>;
                if (arr.size() >= 2 && isNum(arr[0]) && isNum(arr[1])) {
                    var sLat = (arr[0] as Numeric).toDouble();
                    var sLon = (arr[1] as Numeric).toDouble();
                    if (isValidCoord(sLat, sLon)) {
                        _lat = sLat;
                        _lon = sLon;
                        return true;
                    }
                }
            }
        } catch (ex) {
        }

        return false;
    }

    private function fetchMarine() as Void {
        var params = {
            "latitude" => _lat.format("%.4f"),
            "longitude" => _lon.format("%.4f"),
            "hourly" => "wave_height,wave_period,wave_direction,sea_level_height_msl",
            "past_hours" => "6",
            "forecast_hours" => "72",
            "timeformat" => "unixtime",
            "cell_selection" => "sea"
        } as Dictionary<Object, Object>;

        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };

        Communications.makeWebRequest(
            "https://marine-api.open-meteo.com/v1/marine",
            params,
            options,
            method(:onMarineResponse)
        );
    }

    function onMarineResponse(responseCode as Number, data as Communications.ContentType?) as Void {
        try {
            if (responseCode == 200 && data != null && (data instanceof Dictionary)) {
                var root = data as Dictionary<Object, Object?>;
                var hourlyObj = root.get("hourly");
                if (hourlyObj != null && (hourlyObj instanceof Dictionary)) {
                    var h = hourlyObj as Dictionary<Object, Object?>;
                    var timesObj = h.get("time");
                    if (timesObj != null && (timesObj instanceof Array)) {
                        var times = timesObj as Array<Object?>;
                        if (times.size() > 0 && isNum(times[0])) {
                            var t0 = (times[0] as Numeric).toNumber();
                            var count = times.size() > 78 ? 78 : times.size();
                            var wh = packScaledArray(h.get("wave_height"), count, 100.0f);
                            var wp = packScaledArray(h.get("wave_period"), count, 10.0f);
                            var wd = packScaledArray(h.get("wave_direction"), count, 1.0f);
                            var tl = packScaledArray(h.get("sea_level_height_msl"), count, 100.0f);
                            var hasOcean = hasValidSample(wh) || hasValidSample(tl);

                            var cache = {
                                "t0" => t0,
                                "ts" => Time.now().value(),
                                "lat" => _lat.toFloat(),
                                "lon" => _lon.toFloat(),
                                "inland" => !hasOcean,
                                "wh" => wh,
                                "wp" => wp,
                                "wd" => wd,
                                "tl" => tl
                            } as Dictionary<Storage.KeyType, Storage.ValueType>;

                            Storage.setValue(MarineKeys.KEY_MARINE_CACHE, cache);
                            _marineOk = true;
                        }
                    }
                }
            }
        } catch (ex) {
        }

        // Always chain to weather request so wind/temp/rain stay fresh
        try {
            fetchWeather();
        } catch (ex) {
            finishSync();
        }
    }

    private function fetchWeather() as Void {
        var params = {
            "latitude" => _lat.format("%.4f"),
            "longitude" => _lon.format("%.4f"),
            "hourly" => "wind_speed_10m,wind_gusts_10m,wind_direction_10m,temperature_2m,precipitation_probability",
            "wind_speed_unit" => "kn",
            "forecast_days" => "3",
            "timeformat" => "unixtime"
        } as Dictionary<Object, Object>;

        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };

        Communications.makeWebRequest(
            "https://api.open-meteo.com/v1/forecast",
            params,
            options,
            method(:onWeatherResponse)
        );
    }

    function onWeatherResponse(responseCode as Number, data as Communications.ContentType?) as Void {
        try {
            if (responseCode == 200 && data != null && (data instanceof Dictionary)) {
                var root = data as Dictionary<Object, Object?>;
                var hourlyObj = root.get("hourly");
                if (hourlyObj != null && (hourlyObj instanceof Dictionary)) {
                    var h = hourlyObj as Dictionary<Object, Object?>;
                    var timesObj = h.get("time");
                    if (timesObj != null && (timesObj instanceof Array)) {
                        var times = timesObj as Array<Object?>;
                        if (times.size() > 0 && isNum(times[0])) {
                            var t0 = (times[0] as Numeric).toNumber();
                            var count = times.size() > 78 ? 78 : times.size();
                            var ws = packScaledArray(h.get("wind_speed_10m"), count, 10.0f);
                            var wg = packScaledArray(h.get("wind_gusts_10m"), count, 10.0f);
                            var wdir = packScaledArray(h.get("wind_direction_10m"), count, 1.0f);
                            var tc = packScaledArray(h.get("temperature_2m"), count, 10.0f);
                            var pop = packScaledArray(h.get("precipitation_probability"), count, 1.0f);

                            var cache = {
                                "t0" => t0,
                                "ts" => Time.now().value(),
                                "lat" => _lat.toFloat(),
                                "lon" => _lon.toFloat(),
                                "ws" => ws,
                                "wg" => wg,
                                "wdir" => wdir,
                                "tc" => tc,
                                "pop" => pop
                            } as Dictionary<Storage.KeyType, Storage.ValueType>;

                            Storage.setValue(MarineKeys.KEY_WEATHER_CACHE, cache);
                            _weatherOk = true;
                        }
                    }
                }
            }
        } catch (ex) {
        }

        finishSync();
    }

    private function finishSync() as Void {
        try {
            Background.exit({
                "ok" => (_marineOk || _weatherOk),
                "ts" => Time.now().value()
            } as Dictionary<Application.PropertyKeyType, Application.PropertyValueType>);
        } catch (ex) {
        }
    }

    private function packScaledArray(rawObj as Object?, count as Number, scale as Float) as Array<Number> {
        var out = [] as Array<Number>;
        if (rawObj == null || !(rawObj instanceof Array)) {
            for (var i = 0; i < count; i++) {
                out.add(MarineKeys.INVALID_VAL);
            }
            return out;
        }
        var raw = rawObj as Array<Object?>;
        var limit = raw.size() < count ? raw.size() : count;
        for (var i = 0; i < limit; i++) {
            var v = raw[i];
            if (isNum(v)) {
                out.add(Math.round((v as Numeric).toFloat() * scale).toNumber());
            } else {
                out.add(MarineKeys.INVALID_VAL);
            }
        }
        while (out.size() < count) {
            out.add(MarineKeys.INVALID_VAL);
        }
        return out;
    }

    private function hasValidSample(arr as Array<Number>) as Boolean {
        for (var i = 0; i < arr.size(); i++) {
            if (arr[i] != MarineKeys.INVALID_VAL) {
                return true;
            }
        }
        return false;
    }

    private function isValidCoord(lat as Double, lon as Double) as Boolean {
        if (lat < -90.0d || lat > 90.0d || lon < -180.0d || lon > 180.0d) {
            return false;
        }
        if (lat.abs() < 0.0001d && lon.abs() < 0.0001d) {
            return false;
        }
        if (lat.abs() > 89.99d && lon.abs() > 179.99d) {
            return false;
        }
        return true;
    }

    private function isNum(v as Object?) as Boolean {
        return (v instanceof Number) || (v instanceof Float) || (v instanceof Double) || (v instanceof Long);
    }
}
