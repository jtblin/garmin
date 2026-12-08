import Toybox.Activity;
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

module MarineDataProvider {

    const MONTH_NAMES as Array<String> = [
        "JAN", "FEB", "MAR", "APR", "MAY", "JUN",
        "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"
    ];

    const DOW_NAMES as Array<String> = [
        "SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"
    ];

    const CARDINALS as Array<String> = [
        "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
        "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"
    ];

    const MEDIUM_TTL_SEC    = 30;
    const SLOW_TTL_SEC      = 180;
    const SUN_TTL_SEC       = 600;
    const CACHE_MAX_AGE_SEC = 72 * 3600;
    const STALE_BADGE_HOURS = 6;

    var _lastMediumTs as Number = 0;
    var _lastSlowTs as Number = 0;
    var _lastSunTs as Number = 0;
    var _lastDateDay as Number = -1;
    var _lastResyncReqTs as Number = 0;

    var _is24Hour as Boolean = true;
    var _isImperialTemp as Boolean = false;
    var _phoneConnected as Boolean = false;

    // Battery & Date
    var _battPct as Float = 0.0;
    var _battVal as Number = 0;
    var _battText as String = "--";
    var _dateSubtitle as String = "";

    // Tide & Waves (from 72h offline Marine cache)
    var _hasTideCurve as Boolean = false;
    var _marineInland as Boolean = false;
    var _tideNormPts as Array<Float> = [] as Array<Float>;
    var _tideCurFrac as Float = 0.5;
    var _tideCurYNorm as Float = 0.5;
    var _tideMslNorm as Float = 0.5;
    var _tideRising as Boolean = true;
    var _tideNextText as String = "--";
    var _tideRangeText as String = "";

    var _wavesText as String = "--";
    var _wavesRough as Boolean = false;
    var _swellDeg as Number = -1;
    var _swellCardinal as String = "--";

    // Wind, Air Temp & Rain (from 72h Weather cache -> Toybox.Weather fallback)
    var _windText as String = "--";
    var _windStrong as Boolean = false;
    var _windDeg as Number = -1;
    var _windCardinal as String = "--";
    var _tempText as String = "--";
    var _rainText as String = "--";

    // Barometer & Sun (100% live on-watch)
    var _pressText as String = "--";
    var _pressTrend as Number = 0;
    var _sunRising as Boolean = true;
    var _sunText as String = "--";

    // Cache age badge ("6h".."72h", null when fresh)
    var _staleAgeText as String? = null;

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
        refreshBattery();
    }

    function refreshSlowIfNeeded(nowSec as Number) as Void {
        if (SwellHorizonApp.consumeBgUpdated()) {
            _lastSlowTs = 0;
        }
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

        // Resolve & persist coordinates first so background sync always has fresh lat/lon
        var loc = resolveLocation(cond);
        var mTs = refreshMarineFromCache(nowSec);
        var wTs = refreshWeatherFromCache(nowSec, cond);
        updateStaleAge(nowSec, mTs, wTs);
        checkLocationDriftSync(nowSec, loc);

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

    // Public Getters
    function getBatteryPct() as Float { return _battPct; }
    function getBatteryVal() as Number { return _battVal; }
    function getBatteryText() as String { return _battText; }
    function getDateSubtitle() as String { return _dateSubtitle; }

    function hasTideCurve() as Boolean { return _hasTideCurve; }
    function isMarineInland() as Boolean { return _marineInland; }
    function getTideNormPts() as Array<Float> { return _tideNormPts; }
    function getTideCurFrac() as Float { return _tideCurFrac; }
    function getTideCurYNorm() as Float { return _tideCurYNorm; }
    function getTideMslNorm() as Float { return _tideMslNorm; }
    function isTideRising() as Boolean { return _tideRising; }
    function getTideNextText() as String { return _tideNextText; }
    function getTideRangeText() as String { return _tideRangeText; }

    function getWavesText() as String { return _wavesText; }
    function isWavesRough() as Boolean { return _wavesRough; }
    function getSwellDeg() as Number { return _swellDeg; }
    function getSwellCardinal() as String { return _swellCardinal; }

    function getWindText() as String { return _windText; }
    function isWindStrong() as Boolean { return _windStrong; }
    function getWindDeg() as Number { return _windDeg; }
    function getWindCardinal() as String { return _windCardinal; }

    function getTempText() as String { return _tempText; }
    function getRainText() as String { return _rainText; }

    function getPressText() as String { return _pressText; }
    function getPressTrend() as Number { return _pressTrend; }
    function isSunRising() as Boolean { return _sunRising; }
    function getSunText() as String { return _sunText; }
    function getStaleAgeText() as String? { return _staleAgeText; }

    function refreshDeviceSettings() as Void {
        try {
            var settings = System.getDeviceSettings();
            if (settings != null) {
                _is24Hour = settings.is24Hour;
                _isImperialTemp = (settings.temperatureUnits == System.UNIT_STATUTE);
                _phoneConnected = settings.phoneConnected;
            }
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

    // Returns fetchedAt timestamp if marine cache is active within 72h, else 0
    function refreshMarineFromCache(nowSec as Number) as Number {
        _hasTideCurve = false;
        _marineInland = false;
        _tideNormPts = [] as Array<Float>;
        _tideNextText = "--";
        _tideRangeText = "";
        _wavesText = "--";
        _wavesRough = false;
        _swellDeg = -1;
        _swellCardinal = "--";

        try {
            var raw = Storage.getValue(MarineKeys.KEY_MARINE_CACHE);
            if (raw == null || !(raw instanceof Dictionary)) {
                return 0;
            }
            var d = raw as Dictionary<Object, Object?>;
            var t0Obj = d.get("t0");
            var tsObj = d.get("ts");
            if (!isNumeric(t0Obj) || !isNumeric(tsObj)) {
                return 0;
            }
            var t0 = (t0Obj as Numeric).toNumber();
            var fetchedAt = (tsObj as Numeric).toNumber();
            if ((nowSec - fetchedAt) > CACHE_MAX_AGE_SEC) {
                return 0;
            }

            var offsetSec = nowSec - t0;
            if (offsetSec < 0) {
                return 0;
            }
            var idx = offsetSec / 3600;

            // Waves & swell direction
            var whArr = d.get("wh");
            var wpArr = d.get("wp");
            var wdArr = d.get("wd");
            var hCm = getArrayNum(whArr, idx);
            var pTenth = getArrayNum(wpArr, idx);
            var wDir = getArrayNum(wdArr, idx);

            if (hCm != MarineKeys.INVALID_VAL && hCm >= 0) {
                var hm = hCm.toFloat() / 100.0;
                _wavesRough = (hm >= 2.0);
                if (pTenth != MarineKeys.INVALID_VAL && pTenth > 0) {
                    var pSec = Math.round(pTenth.toFloat() / 10.0).toNumber();
                    _wavesText = hm.format("%.1f") + "m " + pSec.format("%d") + "s";
                } else {
                    _wavesText = hm.format("%.1f") + "m";
                }
            }

            if (wDir != MarineKeys.INVALID_VAL && wDir >= 0 && wDir <= 360) {
                _swellDeg = wDir % 360;
                _swellCardinal = degToCardinal(_swellDeg);
            }

            // Tide curve & next HI/LO extremum
            var tlObj = d.get("tl");
            if (tlObj != null && (tlObj instanceof Array)) {
                computeTide(tlObj as Array<Object?>, t0, nowSec, idx);
            }

            var inlandObj = d.get("inland");
            if (!_hasTideCurve && inlandObj != null && (inlandObj instanceof Boolean) && (inlandObj as Boolean)) {
                _marineInland = true;
            }

            return fetchedAt;
        } catch (ex) {
        }
        return 0;
    }

    function computeTide(tlRaw as Array<Object?>, t0 as Number, nowSec as Number, idx as Number) as Void {
        var len = tlRaw.size();
        if (idx < 0 || idx >= len || len < 4) {
            return;
        }

        // Convert to typed int array (in cm)
        var tl = [] as Array<Number>;
        for (var i = 0; i < len; i++) {
            var v = tlRaw[i];
            if (isNumeric(v)) {
                tl.add((v as Numeric).toNumber());
            } else {
                tl.add(MarineKeys.INVALID_VAL);
            }
        }

        // Find min/max across the visible 12h curve window (idx-5 .. idx+7)
        var winStart = idx - 5;
        if (winStart < 0) { winStart = 0; }
        var winEnd = idx + 7;
        if (winEnd >= len) { winEnd = len - 1; }

        var minV = 999999;
        var maxV = -999999;
        var validCount = 0;
        for (var i = winStart; i <= winEnd; i++) {
            var v = tl[i];
            if (v != MarineKeys.INVALID_VAL) {
                if (v < minV) { minV = v; }
                if (v > maxV) { maxV = v; }
                validCount++;
            }
        }

        if (validCount < 3) {
            return;
        }

        var rawDiff = maxV - minV;
        _tideRangeText = (rawDiff.toFloat() / 100.0).format("%.1f") + "m";

        var span = rawDiff;
        if (span < 20) {
            var mid = (minV + maxV) / 2;
            minV = mid - 10;
            maxV = mid + 10;
            span = 20;
        }

        // Build 13 hourly tide values across idx-5 .. idx+7 (in cm as Float)
        var raw13 = [] as Array<Float>;
        var lastValid = (minV + maxV) / 2;
        for (var j = idx - 5; j <= idx + 7; j++) {
            var cIdx = j < 0 ? 0 : (j >= len ? len - 1 : j);
            var rawVal = tl[cIdx];
            if (rawVal == MarineKeys.INVALID_VAL) {
                rawVal = lastValid;
            } else {
                lastValid = rawVal;
            }
            raw13.add(rawVal.toFloat());
        }

        // Fit smooth harmonic tidal model (M2 semidiurnal vs K1 diurnal)
        var wM2 = (2.0d * Math.PI) / 12.42d;
        var wK1 = (2.0d * Math.PI) / 24.84d;
        var m2Fit = fitTideHarmonic(raw13, wM2);
        var k1Fit = fitTideHarmonic(raw13, wK1);
        var bestFit = m2Fit;
        var bestW = wM2;
        if (bestFit == null || (k1Fit != null && (k1Fit[4] < bestFit[4]))) {
            bestFit = k1Fit;
            bestW = wK1;
        }

        var frac = ((nowSec - t0) % 3600).toFloat() / 3600.0;
        var curFrac = (5.0 + frac) / 12.0;
        if (curFrac < 0.0) { curFrac = 0.0; }
        if (curFrac > 1.0) { curFrac = 1.0; }

        // Evaluate 25 smooth points (every 0.5h across 12h)
        var rawSmooth = [] as Array<Float>;
        var curValFit = 0.0;
        if (bestFit != null) {
            for (var s = 0; s <= 24; s++) {
                var t = s.toFloat() * 0.5;
                rawSmooth.add(evalTideHarmonic(bestFit, bestW, t));
            }
            curValFit = evalTideHarmonic(bestFit, bestW, 5.0 + frac);
        } else {
            // Fallback if matrix is singular
            for (var s = 0; s < raw13.size(); s++) {
                rawSmooth.add(raw13[s]);
            }
            curValFit = raw13[5] + (raw13[6] - raw13[5]) * frac;
        }

        var fitMin = rawSmooth[0];
        var fitMax = rawSmooth[0];
        for (var i = 1; i < rawSmooth.size(); i++) {
            if (rawSmooth[i] < fitMin) { fitMin = rawSmooth[i]; }
            if (rawSmooth[i] > fitMax) { fitMax = rawSmooth[i]; }
        }
        if (curValFit < fitMin) { fitMin = curValFit; }
        if (curValFit > fitMax) { fitMax = curValFit; }

        var fitSpan = fitMax - fitMin;
        if (fitSpan < 20.0) {
            var midF = (fitMin + fitMax) * 0.5;
            fitMin = midF - 10.0;
            fitMax = midF + 10.0;
            fitSpan = 20.0;
        }

        // Normalize into [0.06, 0.94] so crests and troughs never clip flat
        var pts = [] as Array<Float>;
        for (var i = 0; i < rawSmooth.size(); i++) {
            var nv = 0.06 + 0.88 * ((rawSmooth[i] - fitMin) / fitSpan);
            if (nv < 0.04) { nv = 0.04; }
            if (nv > 0.96) { nv = 0.96; }
            pts.add(nv);
        }

        var curYNorm = 0.06 + 0.88 * ((curValFit - fitMin) / fitSpan);
        if (curYNorm < 0.04) { curYNorm = 0.04; }
        if (curYNorm > 0.96) { curYNorm = 0.96; }

        var mslNorm = 0.06 + 0.88 * ((0.0 - fitMin) / fitSpan);
        if (mslNorm < 0.15) { mslNorm = 0.15; }
        if (mslNorm > 0.85) { mslNorm = 0.85; }

        _tideNormPts = pts;
        _tideCurFrac = curFrac;
        _tideCurYNorm = curYNorm;
        _tideMslNorm = mslNorm;
        _hasTideCurve = true;

        // Determine current tide slope using interpolated levels around now
        var vNow = interpTide(tl, idx, frac);
        var nextSec = nowSec + 1800;
        var nextOff = nextSec - t0;
        var nextIdx = nextOff / 3600;
        var nextFrac = (nextOff % 3600).toFloat() / 3600.0;
        var vAhead = (nextIdx < len) ? interpTide(tl, nextIdx, nextFrac) : vNow;
        if (vNow != MarineKeys.INVALID_VAL && vAhead != MarineKeys.INVALID_VAL) {
            _tideRising = (vAhead >= vNow);
        }

        // Scan forward up to 18h for next HI (if rising) or LO (if falling)
        var kStart = idx > 1 ? idx : 1;
        var kEnd = idx + 18;
        if (kEnd > len - 2) { kEnd = len - 2; }

        for (var k = kStart; k <= kEnd; k++) {
            var yPrev = tl[k - 1];
            var yCurr = tl[k];
            var yNext = tl[k + 1];
            if (yPrev == MarineKeys.INVALID_VAL || yCurr == MarineKeys.INVALID_VAL || yNext == MarineKeys.INVALID_VAL) {
                continue;
            }

            var isHi = _tideRising && (yCurr >= yPrev) && (yCurr > yNext);
            var isLo = (!_tideRising) && (yCurr <= yPrev) && (yCurr < yNext);
            if (isHi || isLo) {
                var denom = (yPrev - 2 * yCurr + yNext).toFloat();
                var deltaHr = 0.0;
                if (denom.abs() > 0.01) {
                    deltaHr = 0.5 * (yPrev - yNext).toFloat() / denom;
                    if (deltaHr < -0.5) { deltaHr = -0.5; }
                    if (deltaHr > 0.5) { deltaHr = 0.5; }
                }
                var peakSec = t0 + k * 3600 + Math.round(deltaHr * 3600.0).toNumber();
                if (peakSec >= nowSec - 180) {
                    var prefix = isHi ? "HI " : "LO ";
                    _tideNextText = prefix + formatMomentClock(new Time.Moment(peakSec));
                    return;
                }
            }
        }
    }

    // Fit y(t) = c0 + c1*((t-6)/6) + a*cos(w*t) + b*sin(w*t), returns [c0, c1, a, b, sse]
    function fitTideHarmonic(y as Array<Float>, w as Double) as Array<Double>? {
        var mat = [
            [0.0d, 0.0d, 0.0d, 0.0d, 0.0d],
            [0.0d, 0.0d, 0.0d, 0.0d, 0.0d],
            [0.0d, 0.0d, 0.0d, 0.0d, 0.0d],
            [0.0d, 0.0d, 0.0d, 0.0d, 0.0d]
        ] as Array<Array<Double> >;

        for (var t = 0; t < y.size(); t++) {
            var tf = t.toDouble();
            var wt = w * tf;
            var basis = [1.0d, (tf - 6.0d) / 6.0d, Math.cos(wt), Math.sin(wt)] as Array<Double>;
            var yt = y[t].toDouble();
            for (var r = 0; r < 4; r++) {
                for (var c = 0; c < 4; c++) {
                    mat[r][c] += basis[r] * basis[c];
                }
                mat[r][4] += basis[r] * yt;
            }
        }

        // Gaussian elimination with partial pivoting
        for (var i = 0; i < 4; i++) {
            var maxR = i;
            var maxVal = mat[i][i].abs();
            for (var r = i + 1; r < 4; r++) {
                var v = mat[r][i].abs();
                if (v > maxVal) {
                    maxVal = v;
                    maxR = r;
                }
            }
            if (maxVal < 1.0e-8d) {
                return null;
            }
            if (maxR != i) {
                var tmp = mat[i];
                mat[i] = mat[maxR];
                mat[maxR] = tmp;
            }
            var piv = mat[i][i];
            for (var r = i + 1; r < 4; r++) {
                var factor = mat[r][i] / piv;
                for (var c = i; c < 5; c++) {
                    mat[r][c] -= factor * mat[i][c];
                }
            }
        }

        var coef = [0.0d, 0.0d, 0.0d, 0.0d, 0.0d] as Array<Double>;
        for (var i = 3; i >= 0; i--) {
            var sum = mat[i][4];
            for (var c = i + 1; c < 4; c++) {
                sum -= mat[i][c] * coef[c];
            }
            coef[i] = sum / mat[i][i];
        }

        var sse = 0.0d;
        for (var t = 0; t < y.size(); t++) {
            var pred = evalTideHarmonic(coef, w, t.toFloat()).toDouble();
            var diff = pred - y[t].toDouble();
            sse += diff * diff;
        }
        coef[4] = sse;
        return coef;
    }

    function evalTideHarmonic(coef as Array<Double>, w as Double, t as Float) as Float {
        var td = t.toDouble();
        var wt = w * td;
        var val = coef[0] + coef[1] * ((td - 6.0d) / 6.0d) + coef[2] * Math.cos(wt) + coef[3] * Math.sin(wt);
        return val.toFloat();
    }

    function interpTide(tl as Array<Number>, idx as Number, frac as Float) as Number {
        var len = tl.size();
        if (idx < 0 || idx >= len) { return MarineKeys.INVALID_VAL; }
        var v0 = tl[idx];
        if (v0 == MarineKeys.INVALID_VAL) { return MarineKeys.INVALID_VAL; }
        if (idx + 1 >= len) { return v0; }
        var v1 = tl[idx + 1];
        if (v1 == MarineKeys.INVALID_VAL) { return v0; }
        return Math.round(v0.toFloat() + (v1 - v0).toFloat() * frac).toNumber();
    }

    // Returns fetchedAt timestamp if weather cache is active within 72h, else 0 (falls back to Toybox.Weather)
    function refreshWeatherFromCache(nowSec as Number, cond as Weather.CurrentConditions?) as Number {
        _windText = "--";
        _windStrong = false;
        _windDeg = -1;
        _windCardinal = "--";
        _tempText = "--";
        _rainText = "--";

        try {
            var raw = Storage.getValue(MarineKeys.KEY_WEATHER_CACHE);
            if (raw != null && (raw instanceof Dictionary)) {
                var d = raw as Dictionary<Object, Object?>;
                var t0Obj = d.get("t0");
                var tsObj = d.get("ts");
                if (isNumeric(t0Obj) && isNumeric(tsObj)) {
                    var t0 = (t0Obj as Numeric).toNumber();
                    var fetchedAt = (tsObj as Numeric).toNumber();
                    var offsetSec = nowSec - t0;
                    if ((nowSec - fetchedAt) <= CACHE_MAX_AGE_SEC && offsetSec >= 0) {
                        var idx = offsetSec / 3600;
                        var wsTenth = getArrayNum(d.get("ws"), idx);
                        var wgTenth = getArrayNum(d.get("wg"), idx);
                        var wDir = getArrayNum(d.get("wdir"), idx);
                        var tcTenth = getArrayNum(d.get("tc"), idx);
                        var pop = getArrayNum(d.get("pop"), idx);

                        if (wsTenth != MarineKeys.INVALID_VAL && wsTenth >= 0) {
                            var ws = Math.round(wsTenth.toFloat() / 10.0).toNumber();
                            var wg = (wgTenth != MarineKeys.INVALID_VAL && wgTenth >= 0)
                                ? Math.round(wgTenth.toFloat() / 10.0).toNumber()
                                : ws;
                            _windStrong = (wg >= 25 || ws >= 20);
                            if (wg > ws + 1) {
                                _windText = ws.format("%d") + "/" + wg.format("%d") + "kt";
                            } else {
                                _windText = ws.format("%d") + "kt";
                            }
                        }

                        if (wDir != MarineKeys.INVALID_VAL && wDir >= 0 && wDir <= 360) {
                            _windDeg = wDir % 360;
                            _windCardinal = degToCardinal(_windDeg);
                        }

                        if (tcTenth != MarineKeys.INVALID_VAL) {
                            var tempC = tcTenth.toFloat() / 10.0;
                            var dispT = _isImperialTemp ? (tempC * 1.8 + 32.0) : tempC;
                            _tempText = Math.round(dispT).toNumber().format("%d") + "°";
                        }

                        if (pop != MarineKeys.INVALID_VAL && pop >= 0 && pop <= 100) {
                            _rainText = pop.format("%d") + "%";
                        }

                        if (!_windText.equals("--") || !_tempText.equals("--")) {
                            return fetchedAt;
                        }
                    }
                }
            }
        } catch (ex) {
        }

        // Pre-sync fallback: use Garmin Toybox.Weather
        try {
            if (cond != null) {
                if (cond.temperature != null) {
                    var tc = (cond.temperature as Numeric).toFloat();
                    var dt = _isImperialTemp ? (tc * 1.8 + 32.0) : tc;
                    _tempText = Math.round(dt).toNumber().format("%d") + "°";
                }
                if (cond.precipitationChance != null) {
                    var rain = cond.precipitationChance as Number;
                    if (rain >= 0 && rain <= 100) {
                        _rainText = rain.format("%d") + "%";
                    }
                }
                if (cond.windSpeed != null) {
                    var wsMs = (cond.windSpeed as Numeric).toFloat();
                    if (wsMs >= 0.0) {
                        var kn = Math.round(wsMs * 1.943844).toNumber();
                        _windText = kn.format("%d") + "kt";
                        _windStrong = (kn >= 20);
                    }
                }
                if (cond.windBearing != null) {
                    var wb = cond.windBearing as Number;
                    if (wb >= 0 && wb <= 360) {
                        _windDeg = wb % 360;
                        _windCardinal = degToCardinal(_windDeg);
                    }
                }
            }
        } catch (ex) {
        }
        return 0;
    }

    function updateStaleAge(nowSec as Number, mTs as Number, wTs as Number) as Void {
        var oldestTs = 0;
        if (mTs > 0 && wTs > 0) {
            oldestTs = mTs < wTs ? mTs : wTs;
        } else if (mTs > 0) {
            oldestTs = mTs;
        } else if (wTs > 0) {
            oldestTs = wTs;
        }

        if (oldestTs > 0) {
            var ageHours = (nowSec - oldestTs) / 3600;
            if (ageHours >= STALE_BADGE_HOURS && ageHours <= 72) {
                _staleAgeText = ageHours.format("%d") + "h";
                return;
            }
        }
        _staleAgeText = null;
    }

    // Trigger background sync when cache is missing or location drifted > ~16 km while connected
    function checkLocationDriftSync(nowSec as Number, loc as Position.Location?) as Void {
        if (!_phoneConnected || loc == null) {
            return;
        }
        if ((nowSec - _lastResyncReqTs) < 360) {
            return;
        }
        try {
            var deg = loc.toDegrees();
            var lat = deg[0];
            var lon = deg[1];
            var raw = Storage.getValue(MarineKeys.KEY_MARINE_CACHE);
            if (raw == null || !(raw instanceof Dictionary)) {
                _lastResyncReqTs = nowSec;
                SwellHorizonApp.requestImmediateSync();
                return;
            }
            var d = raw as Dictionary<Object, Object?>;
            var cLatObj = d.get("lat");
            var cLonObj = d.get("lon");
            if (isNumeric(cLatObj) && isNumeric(cLonObj)) {
                var cLat = (cLatObj as Numeric).toDouble();
                var cLon = (cLonObj as Numeric).toDouble();
                if ((lat - cLat).abs() > 0.15d || (lon - cLon).abs() > 0.15d) {
                    _lastResyncReqTs = nowSec;
                    SwellHorizonApp.requestImmediateSync();
                }
            }
        } catch (ex) {
        }
    }

    // 100% Live On-Watch Barometer + 3h Trend
    function refreshPressure(cond as Weather.CurrentConditions?) as Void {
        var displayHpa = null as Float?;
        var latestHistHpa = null as Float?;
        var oldestHistHpa = null as Float?;
        var latestHistTs = 0;
        var oldestHistTs = 0;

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

    // 100% Offline Sunrise / Sunset
    function computeNextSun(cond as Weather.CurrentConditions?) as Void {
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
                        _sunRising = true;
                        _sunText = formatSecOfDay(srSec);
                        return;
                    }
                    if (ssSec != null && ssSec >= 0 && nowSecOfDay < ssSec) {
                        _sunRising = false;
                        _sunText = formatSecOfDay(ssSec);
                        return;
                    }
                    if (srSec != null && srSec >= 0) {
                        _sunRising = true;
                        _sunText = formatSecOfDay(srSec);
                        return;
                    }
                }
            }
        } catch (ex) {
        }

        try {
            var loc = resolveLocation(cond);
            if (loc != null && (Toybox has :Weather)) {
                var now = Time.now();
                var sunrise = Weather.getSunrise(loc, now);
                var sunset = Weather.getSunset(loc, now);

                if (sunrise != null && now.lessThan(sunrise)) {
                    _sunRising = true;
                    _sunText = formatMomentClock(sunrise);
                    return;
                }
                if (sunset != null && now.lessThan(sunset)) {
                    _sunRising = false;
                    _sunText = formatMomentClock(sunset);
                    return;
                }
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
                    _sunRising = true;
                    _sunText = formatMomentClock(nextSunrise);
                    return;
                }
            }
        } catch (ex) {
        }

        _sunRising = true;
        _sunText = "--";
    }

    function resolveLocation(cond as Weather.CurrentConditions?) as Position.Location? {
        var loc = null as Position.Location?;

        try {
            var posInfo = Position.getInfo();
            if (posInfo != null && posInfo.position != null && posInfo.accuracy != Position.QUALITY_NOT_AVAILABLE) {
                loc = posInfo.position;
            }
            if (loc == null) {
                var actInfo = Activity.getActivityInfo();
                if (actInfo != null && actInfo.currentLocation != null) {
                    loc = actInfo.currentLocation;
                }
            }
            if (loc == null && cond != null && cond.observationLocationPosition != null) {
                loc = cond.observationLocationPosition;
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

        try {
            var stored = Storage.getValue(MarineKeys.KEY_LAST_LOC);
            if (stored != null && (stored instanceof Array)) {
                var arr = stored as Array<Object?>;
                if (arr.size() >= 2 && isNumeric(arr[0]) && isNumeric(arr[1])) {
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

    function persistLocationIfMoved(lat as Double, lon as Double) as Void {
        try {
            var stored = Storage.getValue(MarineKeys.KEY_LAST_LOC);
            if (stored != null && (stored instanceof Array)) {
                var arr = stored as Array<Object?>;
                if (arr.size() >= 2 && isNumeric(arr[0]) && isNumeric(arr[1])) {
                    var prevLat = (arr[0] as Numeric).toDouble();
                    var prevLon = (arr[1] as Numeric).toDouble();
                    if ((lat - prevLat).abs() < 0.05d && (lon - prevLon).abs() < 0.05d) {
                        return;
                    }
                }
            }
            Storage.setValue(MarineKeys.KEY_LAST_LOC, [lat, lon] as Array<Storage.ValueType>);
        } catch (ex) {
        }
    }

    function getArrayNum(arrObj as Object?, idx as Number) as Number {
        if (arrObj == null || !(arrObj instanceof Array)) {
            return MarineKeys.INVALID_VAL;
        }
        var arr = arrObj as Array<Object?>;
        if (idx < 0 || idx >= arr.size()) {
            return MarineKeys.INVALID_VAL;
        }
        var v = arr[idx];
        return isNumeric(v) ? (v as Numeric).toNumber() : MarineKeys.INVALID_VAL;
    }

    function degToCardinal(deg as Number) as String {
        if (deg < 0 || deg > 360) {
            return "--";
        }
        var idx = ((deg.toFloat() + 11.25f) / 22.5f).toNumber() % 16;
        return CARDINALS[idx];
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
