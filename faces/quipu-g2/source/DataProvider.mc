import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Application.Storage;
import Toybox.Complications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.Weather;

module DataProvider {

    const MONTH_NAMES as Array<String> = [
        "JAN", "FEB", "MAR", "APR", "MAY", "JUN",
        "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"
    ];

    const DOW_NAMES as Array<String> = [
        "SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"
    ];

    const STORAGE_KEY_LAST_LOC = "lastLoc";
    const MEDIUM_TTL_SEC = 30;
    const SLOW_TTL_SEC = 180;
    const SUN_TTL_SEC = 600;
    const WIND_HOLD_SEC = 7200;

    // Tiered cache timestamps (epoch seconds)
    var _lastMediumTs as Number = 0;
    var _lastSlowTs as Number = 0;
    var _lastSunTs as Number = 0;
    var _lastDateDay as Number = -1;

    // Cached device settings
    var _is24Hour as Boolean = true;
    var _isImperialTemp as Boolean = false;

    // Cached medium-tier values (steps, kcal, battery, HR history fallback)
    var _stepsText as String = "0";
    var _stepsPct as Float = 0.0;
    var _stepsPctText as String = "0%";
    var _kcalText as String = "--";
    var _battPct as Float = 0.0;
    var _battVal as Number = 0;
    var _battText as String = "--";
    var _hrFallback as String = "--";

    // Cached slow-tier values (weather trio, wind, body battery, pressure)
    var _rainText as String = "--";
    var _tempText as String = "--";
    var _humText as String = "--";
    var _windText as String = "--";
    var _lastWindTs as Number = 0;
    var _energyText as String = "--";
    var _pressText as String = "--";
    var _pressTrend as Number = 0;

    // Cached date & sun values
    var _dateSubtitle as String = "";
    var _sunLabel as String = "SUN";
    var _sunText as String = "--";

    function invalidateCache() as Void {
        _lastMediumTs = 0;
        _lastSlowTs = 0;
        _lastSunTs = 0;
    }

    function refreshMediumIfNeeded(nowSec as Number) as Void {
        if ((nowSec - _lastMediumTs) < MEDIUM_TTL_SEC) {
            return;
        }
        _lastMediumTs = nowSec;
        refreshDeviceSettings();
        refreshActivityMonitor();
        refreshBattery();
        refreshHeartRateFallback(nowSec);
    }

    function refreshSlowIfNeeded(nowSec as Number) as Void {
        if ((nowSec - _lastSlowTs) < SLOW_TTL_SEC) {
            return;
        }
        _lastSlowTs = nowSec;

        var cond = null as Weather.CurrentConditions?;
        try {
            if (Toybox has :Weather) {
                cond = Weather.getCurrentConditions();
            }
        } catch (ex) {
            cond = null;
        }

        refreshWeatherTrio(cond);
        refreshWind(cond, nowSec);
        refreshBodyBattery();
        refreshPressure(cond);
        refreshSunIfNeeded(nowSec, cond, false);
    }

    function refreshDateIfNeeded(now as Time.Moment) as Void {
        try {
            var tInfo = Gregorian.info(now, Time.FORMAT_SHORT);
            var dayNum = tInfo.day as Number;
            if (dayNum == _lastDateDay && _dateSubtitle.length() > 0) {
                return;
            }
            _lastDateDay = dayNum;
            var monthIdx = (tInfo.month as Number) - 1;
            var monthStr = (monthIdx >= 0 && monthIdx < 12) ? MONTH_NAMES[monthIdx] : "";
            var dowStr = dowName(tInfo.day_of_week as Number);
            _dateSubtitle = dowStr + " " + dayNum.format("%02d") + " " + monthStr;
            // Force sun recomputation on day rollover
            _lastSunTs = 0;
        } catch (ex) {
        }
    }

    function refreshSunIfNeeded(nowSec as Number, cond as Weather.CurrentConditions?, force as Boolean) as Void {
        if (!force && (nowSec - _lastSunTs) < SUN_TTL_SEC && !_sunText.equals("--")) {
            return;
        }
        _lastSunTs = nowSec;
        computeNextSun(cond);
    }

    function getIs24Hour() as Boolean {
        return _is24Hour;
    }

    function formatClockTime(hour24 as Number, minute as Number) as String {
        if (_is24Hour) {
            return hour24.format("%02d") + ":" + minute.format("%02d");
        }
        var h12 = hour24 % 12;
        if (h12 == 0) {
            h12 = 12;
        }
        return h12.format("%d") + ":" + minute.format("%02d");
    }

    // 1 Hz awake live HR with cached history fallback
    function getHeartRateText() as String {
        try {
            var actInfo = Activity.getActivityInfo();
            if (actInfo != null && actInfo.currentHeartRate != null) {
                var hr = actInfo.currentHeartRate as Number;
                if (hr > 0 && hr < 255) {
                    return hr.format("%d");
                }
            }
        } catch (ex) {
        }
        return _hrFallback;
    }

    function getStepsText() as String { return _stepsText; }
    function getStepsPct() as Float { return _stepsPct; }
    function getStepsPctText() as String { return _stepsPctText; }
    function getCaloriesText() as String { return _kcalText; }
    function getBatteryPct() as Float { return _battPct; }
    function getBatteryVal() as Number { return _battVal; }
    function getBatteryText() as String { return _battText; }
    function getRainText() as String { return _rainText; }
    function getTempText() as String { return _tempText; }
    function getHumText() as String { return _humText; }
    function getWindText() as String { return _windText; }
    function getEnergyText() as String { return _energyText; }
    function getPressText() as String { return _pressText; }
    function getPressTrend() as Number { return _pressTrend; }
    function getDateSubtitle() as String { return _dateSubtitle; }
    function getSunLabel() as String { return _sunLabel; }
    function getSunText() as String { return _sunText; }

    function refreshDeviceSettings() as Void {
        try {
            var settings = System.getDeviceSettings();
            if (settings != null) {
                _is24Hour = settings.is24Hour;
                _isImperialTemp = (settings.temperatureUnits == System.UNIT_STATUTE);
            }
        } catch (ex) {
        }
    }

    function refreshActivityMonitor() as Void {
        try {
            var info = ActivityMonitor.getInfo();
            var steps = 0;
            var goal = 10000;
            if (info != null) {
                if (info.steps != null) {
                    steps = info.steps as Number;
                }
                if (info.stepGoal != null && (info.stepGoal as Number) > 0) {
                    goal = info.stepGoal as Number;
                }
                if (info.calories != null) {
                    _kcalText = (info.calories as Number).format("%d");
                } else {
                    _kcalText = "--";
                }
            }
            var pct = steps.toFloat() / goal.toFloat();
            if (pct < 0.0) {
                pct = 0.0;
            }
            _stepsPct = pct > 1.0 ? 1.0 : pct;
            _stepsText = steps.format("%d");
            _stepsPctText = Math.round(pct * 100.0).toNumber().format("%d") + "%";
        } catch (ex) {
        }
    }

    function refreshBattery() as Void {
        try {
            var stats = System.getSystemStats();
            if (stats != null && stats.battery != null) {
                var batt = (stats.battery as Numeric).toFloat();
                var pct = batt / 100.0;
                if (pct < 0.0) { pct = 0.0; }
                if (pct > 1.0) { pct = 1.0; }
                _battPct = pct;
                _battVal = Math.round(batt).toNumber();
                _battText = _battVal.format("%d") + "%";
            }
        } catch (ex) {
        }
    }

    function refreshHeartRateFallback(nowSec as Number) as Void {
        try {
            if (ActivityMonitor has :getHeartRateHistory) {
                var iter = ActivityMonitor.getHeartRateHistory(5, true);
                if (iter != null) {
                    var sample = iter.next();
                    while (sample != null) {
                        if (sample.heartRate != null && sample.heartRate != ActivityMonitor.INVALID_HR_SAMPLE) {
                            var hr = sample.heartRate as Number;
                            var when = sample.when;
                            var fresh = (when == null) || ((nowSec - when.value()) <= 600);
                            if (hr > 0 && hr < 255 && fresh) {
                                _hrFallback = hr.format("%d");
                                return;
                            }
                        }
                        sample = iter.next();
                    }
                }
            }
        } catch (ex) {
        }
        _hrFallback = "--";
    }

    function refreshWeatherTrio(cond as Weather.CurrentConditions?) as Void {
        _rainText = "--";
        _tempText = "--";
        _humText = "--";
        try {
            if (cond != null) {
                if (cond.precipitationChance != null) {
                    var rain = cond.precipitationChance as Number;
                    if (rain >= 0 && rain <= 100) {
                        _rainText = rain.format("%d") + "%";
                    }
                }
                if (cond.temperature != null) {
                    var tempC = (cond.temperature as Numeric).toFloat();
                    var tempDisp = _isImperialTemp ? (tempC * 1.8 + 32.0) : tempC;
                    _tempText = Math.round(tempDisp).toNumber().format("%d") + "°";
                }
                if (cond.relativeHumidity != null) {
                    var hum = cond.relativeHumidity as Number;
                    if (hum >= 0 && hum <= 100) {
                        _humText = hum.format("%d") + "%";
                    }
                }
            }
        } catch (ex) {
        }
    }

    // Wind speed in knots: CurrentConditions -> HourlyForecast closest slot -> short-TTL cache
    function refreshWind(cond as Weather.CurrentConditions?, nowSec as Number) as Void {
        var wsMs = null as Float?;
        try {
            if (cond != null && cond.windSpeed != null) {
                var curWs = (cond.windSpeed as Numeric).toFloat();
                if (curWs >= 0.0) {
                    wsMs = curWs;
                }
            }
            if (wsMs == null && (Toybox has :Weather)) {
                var hourly = Weather.getHourlyForecast();
                if (hourly != null) {
                    var bestDelta = 7201;
                    for (var i = 0; i < hourly.size(); i++) {
                        var h = hourly[i];
                        if (h != null && h.windSpeed != null) {
                            var hWs = (h.windSpeed as Numeric).toFloat();
                            if (hWs >= 0.0) {
                                var delta = 0;
                                var ft = h.forecastTime;
                                if (ft != null) {
                                    delta = (ft.value() - nowSec).abs();
                                }
                                if (delta < bestDelta) {
                                    bestDelta = delta;
                                    wsMs = hWs;
                                }
                            }
                        }
                    }
                }
            }
        } catch (ex) {
        }

        if (wsMs != null) {
            var knts = Math.round(wsMs * 1.943844).toNumber();
            _windText = knts.format("%d");
            _lastWindTs = nowSec;
        } else if ((nowSec - _lastWindTs) > WIND_HOLD_SEC) {
            _windText = "--";
        }
    }

    // Body Battery: API 5.1 Complication primary -> SensorHistory (:period => 10) fallback with 0..100 bounds
    function refreshBodyBattery() as Void {
        try {
            if (Toybox has :Complications) {
                var comp = Complications.getComplication(new Complications.Id(Complications.COMPLICATION_TYPE_BODY_BATTERY));
                if (comp != null && comp.value != null && isNumeric(comp.value)) {
                    var cv = Math.round((comp.value as Numeric).toFloat()).toNumber();
                    if (cv >= 0 && cv <= 100) {
                        _energyText = cv.format("%d");
                        return;
                    }
                }
            }
        } catch (ex) {
        }

        try {
            if ((Toybox has :SensorHistory) && (SensorHistory has :getBodyBatteryHistory)) {
                var iter = SensorHistory.getBodyBatteryHistory({
                    :period => 10,
                    :order => SensorHistory.ORDER_NEWEST_FIRST
                });
                if (iter != null) {
                    var sample = iter.next();
                    while (sample != null) {
                        if (sample.data != null) {
                            var v = Math.round((sample.data as Numeric).toFloat()).toNumber();
                            if (v >= 0 && v <= 100) {
                                _energyText = v.format("%d");
                                return;
                            }
                        }
                        sample = iter.next();
                    }
                }
            }
        } catch (ex) {
        }
        _energyText = "--";
    }

    // Sea-level pressure (hPa) + 3-hour meteorological trend (>= 1h actual span, +/- 1.2 hPa threshold)
    function refreshPressure(cond as Weather.CurrentConditions?) as Void {
        var displayHpa = null as Float?;
        var latestHistHpa = null as Float?;
        var oldestHistHpa = null as Float?;
        var latestHistTs = 0;
        var oldestHistTs = 0;

        // 1. Prefer API 5.1 Sea-Level Pressure Complication for calibrated hPa readout
        try {
            if (Toybox has :Complications) {
                var comp = Complications.getComplication(new Complications.Id(Complications.COMPLICATION_TYPE_SEA_LEVEL_PRESSURE));
                if (comp != null && comp.value != null && isNumeric(comp.value)) {
                    var chpa = (comp.value as Numeric).toFloat() / 100.0;
                    if (chpa >= 300.0 && chpa <= 1200.0) {
                        displayHpa = chpa;
                    }
                }
            }
        } catch (ex) {
        }

        // 2. Query 3-hour pressure history for meteorological trend
        try {
            if ((Toybox has :SensorHistory) && (SensorHistory has :getPressureHistory)) {
                var iter = SensorHistory.getPressureHistory({
                    :period => new Time.Duration(3 * 3600),
                    :order => SensorHistory.ORDER_NEWEST_FIRST
                });
                if (iter != null) {
                    var sample = iter.next();
                    while (sample != null) {
                        if (sample.data != null) {
                            var hpa = (sample.data as Numeric).toFloat() / 100.0;
                            if (hpa >= 300.0 && hpa <= 1200.0) {
                                var ts = sample.when != null ? sample.when.value() : 0;
                                if (latestHistHpa == null) {
                                    latestHistHpa = hpa;
                                    latestHistTs = ts;
                                }
                                oldestHistHpa = hpa;
                                oldestHistTs = ts;
                            }
                        }
                        sample = iter.next();
                    }
                }
            }
        } catch (ex) {
        }

        // 3. Fallback chain for displayed hPa
        if (displayHpa == null) {
            try {
                var actInfo = Activity.getActivityInfo();
                if (actInfo != null && actInfo.meanSeaLevelPressure != null) {
                    var msl = (actInfo.meanSeaLevelPressure as Numeric).toFloat() / 100.0;
                    if (msl >= 300.0 && msl <= 1200.0) {
                        displayHpa = msl;
                    }
                }
                if (displayHpa == null && latestHistHpa != null) {
                    displayHpa = latestHistHpa;
                }
                if (displayHpa == null && actInfo != null && actInfo.ambientPressure != null) {
                    var amb = (actInfo.ambientPressure as Numeric).toFloat() / 100.0;
                    if (amb >= 300.0 && amb <= 1200.0) {
                        displayHpa = amb;
                    }
                }
            } catch (ex) {
            }
        }

        if (displayHpa == null && cond != null && (cond has :pressure) && cond.pressure != null) {
            var wp = (cond.pressure as Numeric).toFloat() / 100.0;
            if (wp >= 300.0 && wp <= 1200.0) {
                displayHpa = wp;
            }
        }

        if (displayHpa == null) {
            _pressText = "--";
            _pressTrend = 0;
            return;
        }

        var trend = 0;
        if (latestHistHpa != null && oldestHistHpa != null && (latestHistTs - oldestHistTs) >= 3600) {
            var diff = latestHistHpa - oldestHistHpa;
            if (diff >= 1.2) {
                trend = 1;
            } else if (diff <= -1.2) {
                trend = -1;
            }
        }

        _pressText = Math.round(displayHpa).toNumber().format("%d");
        _pressTrend = trend;
    }

    // Sunrise / Sunset: API 5.1 Complications primary -> Weather + Location/Storage fallback
    function computeNextSun(cond as Weather.CurrentConditions?) as Void {
        // 1. Primary: Native OS Complications (works offline & post-reboot)
        try {
            if (Toybox has :Complications) {
                var srComp = Complications.getComplication(new Complications.Id(Complications.COMPLICATION_TYPE_SUNRISE));
                var ssComp = Complications.getComplication(new Complications.Id(Complications.COMPLICATION_TYPE_SUNSET));
                var srSec = (srComp != null && srComp.value != null && (srComp.value instanceof Number)) ? (srComp.value as Number) : null;
                var ssSec = (ssComp != null && ssComp.value != null && (ssComp.value instanceof Number)) ? (ssComp.value as Number) : null;

                if (srSec != null || ssSec != null) {
                    var clock = System.getClockTime();
                    var nowSecOfDay = clock.hour * 3600 + clock.min * 60 + clock.sec;
                    if (srSec != null && srSec >= 0 && nowSecOfDay < srSec) {
                        _sunLabel = "SUNRISE";
                        _sunText = formatSecOfDay(srSec);
                        return;
                    }
                    if (ssSec != null && ssSec >= 0 && nowSecOfDay < ssSec) {
                        _sunLabel = "SUNSET";
                        _sunText = formatSecOfDay(ssSec);
                        return;
                    }
                    if (srSec != null && srSec >= 0) {
                        _sunLabel = "SUNRISE";
                        _sunText = formatSecOfDay(srSec);
                        return;
                    }
                }
            }
        } catch (ex) {
        }

        // 2. Fallback: Weather.getSunrise/getSunset with persisted GPS location
        try {
            var loc = resolveLocation(cond);
            if (loc != null && (Toybox has :Weather)) {
                var now = Time.now();
                var sunrise = Weather.getSunrise(loc, now);
                var sunset = Weather.getSunset(loc, now);

                if (sunrise != null && now.lessThan(sunrise)) {
                    _sunLabel = "SUNRISE";
                    _sunText = formatMomentClock(sunrise);
                    return;
                }
                if (sunset != null && now.lessThan(sunset)) {
                    _sunLabel = "SUNSET";
                    _sunText = formatMomentClock(sunset);
                    return;
                }
                // DST-safe tomorrow noon moment
                var tInfo = Gregorian.info(now, Time.FORMAT_SHORT);
                var tomorrowNoon = Gregorian.moment({
                    :year => tInfo.year as Number,
                    :month => tInfo.month as Number,
                    :day => (tInfo.day as Number) + 1,
                    :hour => 12,
                    :minute => 0,
                    :second => 0
                });
                var nextSunrise = Weather.getSunrise(loc, tomorrowNoon);
                if (nextSunrise != null) {
                    _sunLabel = "SUNRISE";
                    _sunText = formatMomentClock(nextSunrise);
                    return;
                }
            }
        } catch (ex) {
        }

        _sunLabel = "SUN";
        _sunText = "--";
    }

    function resolveLocation(cond as Weather.CurrentConditions?) as Position.Location? {
        var loc = null as Position.Location?;

        try {
            if (cond != null && cond.observationLocationPosition != null) {
                loc = cond.observationLocationPosition;
            }
            if (loc == null) {
                var actInfo = Activity.getActivityInfo();
                if (actInfo != null && actInfo.currentLocation != null) {
                    loc = actInfo.currentLocation;
                }
            }
            if (loc == null) {
                var posInfo = Position.getInfo();
                if (posInfo != null && posInfo.position != null && posInfo.accuracy != Position.QUALITY_NOT_AVAILABLE) {
                    loc = posInfo.position;
                }
            }
        } catch (ex) {
            loc = null;
        }

        if (loc != null) {
            var deg = loc.toDegrees();
            var lat = deg[0];
            var lon = deg[1];
            if (isValidCoord(lat, lon)) {
                persistLocationIfMoved(lat, lon);
                return loc;
            }
        }

        // Fallback to persisted coordinate in Application.Storage
        try {
            var stored = Storage.getValue(STORAGE_KEY_LAST_LOC);
            if (stored != null && (stored instanceof Array)) {
                var arr = stored as Array<Object?>;
                if (arr.size() == 2 && isNumeric(arr[0]) && isNumeric(arr[1])) {
                    var sLat = (arr[0] as Numeric).toDouble();
                    var sLon = (arr[1] as Numeric).toDouble();
                    if (isValidCoord(sLat, sLon)) {
                        return new Position.Location({
                            :latitude => sLat,
                            :longitude => sLon,
                            :format => :degrees
                        });
                    }
                }
            }
        } catch (ex) {
        }
        return null;
    }

    function isValidCoord(lat as Double, lon as Double) as Boolean {
        if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) {
            return false;
        }
        // Reject Garmin uninitialized (0, 0) or (180, 180) sentinels
        if (lat.abs() < 0.0001 && lon.abs() < 0.0001) {
            return false;
        }
        if (lat.abs() > 89.99 && lon.abs() > 179.99) {
            return false;
        }
        return true;
    }

    function persistLocationIfMoved(lat as Double, lon as Double) as Void {
        try {
            var stored = Storage.getValue(STORAGE_KEY_LAST_LOC);
            if (stored != null && (stored instanceof Array)) {
                var arr = stored as Array<Object?>;
                if (arr.size() == 2 && isNumeric(arr[0]) && isNumeric(arr[1])) {
                    var prevLat = (arr[0] as Numeric).toDouble();
                    var prevLon = (arr[1] as Numeric).toDouble();
                    if ((lat - prevLat).abs() < 0.05 && (lon - prevLon).abs() < 0.05) {
                        return;
                    }
                }
            }
            Storage.setValue(STORAGE_KEY_LAST_LOC, [lat, lon] as Array<Storage.ValueType>);
        } catch (ex) {
        }
    }

    function formatSecOfDay(secOfDay as Number) as String {
        var clamped = secOfDay % 86400;
        var h = clamped / 3600;
        var m = (clamped % 3600) / 60;
        return formatClockTime(h, m);
    }

    function formatMomentClock(m as Time.Moment) as String {
        var info = Gregorian.info(m, Time.FORMAT_SHORT);
        return formatClockTime(info.hour as Number, info.min as Number);
    }

    function isNumeric(v as Object?) as Boolean {
        return (v instanceof Number) || (v instanceof Float) || (v instanceof Double) || (v instanceof Long);
    }

    function dowName(dow as Number) as String {
        var idx = dow - 1;
        if (idx >= 0 && idx < 7) {
            return DOW_NAMES[idx];
        }
        return "";
    }
}
