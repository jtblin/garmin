import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

class SwellHorizonView extends WatchUi.WatchFace {

    // Palette — Awake
    private const COL_BG         = 0x000000;
    private const COL_WHITE      = 0xFFFFFF;
    private const COL_SOFT_WHITE = 0xDCE1E8;
    private const COL_LABEL      = 0x94A3B8;
    private const COL_DATE       = 0xCBD5E1;
    private const COL_DIVIDER    = 0x262D35;
    private const COL_TRACK      = 0x1E252D;
    private const COL_CYAN       = 0x2DD4BF;
    private const COL_TIDE_PAST  = 0x4E7A82;
    private const COL_TEAL_DIM   = 0x134E4A;
    private const COL_SKY        = 0x38BDF8;
    private const COL_AMBER      = 0xF59E0B;
    private const COL_AMBER_DIM  = 0x2A1D08;
    private const COL_RED        = 0xEF4444;

    // Palette — Medium AOD (<10% AMOLED luminance)
    private const AOD_CLOCK      = 0x7A8088;
    private const AOD_TEXT       = 0x565C64;
    private const AOD_MUTED      = 0x424850;
    private const AOD_CYAN       = 0x1A6B63;
    private const AOD_SKY        = 0x225870;
    private const AOD_TRACK      = 0x14181D;
    private const AOD_AMBER      = 0x7A5210;
    private const AOD_RED        = 0x7A2828;

    // Layout coordinates (390x390 round AMOLED — High-Legibility Boat Edition)
    private const ARC_RADIUS     = 182;
    private const Y_TIDE_CURVE   = 48;
    private const Y_TIDE_TEXT    = 84;
    private const Y_DIV_TOP      = 104;
    private const Y_UPPER_ROW    = 136;
    private const Y_CLOCK        = 200;
    private const Y_DATE_STRIP   = 254;
    private const Y_DIV_BOT      = 274;
    private const Y_LOWER_ROW    = 310;

    private var _isSleeping as Boolean = false;
    private var _fontVal32 as FontResource?;
    private var _fontVal28 as FontResource?;
    private var _fontStrip20 as FontResource?;
    private var _fontBadge15 as FontResource?;

    function initialize() {
        WatchFace.initialize();
    }

    function onLayout(dc as Dc) as Void {
        if (_fontVal32 == null) {
            _fontVal32 = WatchUi.loadResource(Rez.Fonts.FontVal32) as FontResource;
        }
        if (_fontVal28 == null) {
            _fontVal28 = WatchUi.loadResource(Rez.Fonts.FontVal28) as FontResource;
        }
        if (_fontStrip20 == null) {
            _fontStrip20 = WatchUi.loadResource(Rez.Fonts.FontStrip20) as FontResource;
        }
        if (_fontBadge15 == null) {
            _fontBadge15 = WatchUi.loadResource(Rez.Fonts.FontBadge15) as FontResource;
        }
        MarineRenderer.init(dc.getWidth() / 2, dc.getHeight() / 2, ARC_RADIUS);
    }

    function onShow() as Void {
        MarineDataProvider.invalidateCache();
    }

    function onHide() as Void {
    }

    function onEnterSleep() as Void {
        _isSleeping = true;
        WatchUi.requestUpdate();
    }

    function onExitSleep() as Void {
        _isSleeping = false;
        MarineDataProvider.invalidateCache();
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Dc) as Void {
        if ((System has :getDisplayMode) && System.getDisplayMode() == System.DISPLAY_MODE_OFF) {
            dc.setColor(COL_BG, COL_BG);
            dc.clear();
            return;
        }

        var cx = dc.getWidth() / 2;
        var cy = dc.getHeight() / 2;

        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }

        dc.setColor(COL_BG, COL_BG);
        dc.clear();

        var now = Time.now();
        var nowSec = now.value();
        MarineDataProvider.refreshDateIfNeeded(now);
        MarineDataProvider.refreshMediumIfNeeded(nowSec);
        MarineDataProvider.refreshSlowIfNeeded(nowSec);

        var clockTime = System.getClockTime();
        var timeStr = MarineDataProvider.formatClockTime(clockTime.hour, clockTime.min);

        if (_isSleeping) {
            drawMediumAOD(dc, cx, cy, clockTime.min, timeStr);
            return;
        }

        drawAwake(dc, cx, cy, timeStr);
    }

    private function drawAwake(
        dc as Dc,
        cx as Number,
        cy as Number,
        timeStr as String
    ) as Void {
        var fVal32 = _fontVal32 != null ? _fontVal32 : Graphics.FONT_MEDIUM;
        var fVal28 = _fontVal28 != null ? _fontVal28 : Graphics.FONT_SMALL;
        var fStrip = _fontStrip20 != null ? _fontStrip20 : Graphics.FONT_XTINY;
        var fBadge = _fontBadge15 != null ? _fontBadge15 : Graphics.FONT_XTINY;

        drawTopTideSection(dc, cx, fStrip, fBadge);
        drawUpperMarineRow(dc, cx, fVal28);
        drawCenterHero(dc, cx, timeStr, fStrip);
        drawLowerMarineRow(dc, cx, fVal32);
        drawBottomSection(dc, cx, cy, fBadge);
    }

    private function drawTopTideSection(
        dc as Dc,
        cx as Number,
        fStrip as FontResource or Graphics.FontDefinition,
        fBadge as FontResource or Graphics.FontDefinition
    ) as Void {
        var rising = MarineDataProvider.isTideRising();
        var tideAccent = rising ? COL_CYAN : COL_SKY;

        if (MarineDataProvider.hasTideCurve()) {
            MarineRenderer.drawTideCurve(
                dc, 96, 294, Y_TIDE_CURVE, 16,
                MarineDataProvider.getTideNormPts(),
                MarineDataProvider.getTideCurFrac(),
                MarineDataProvider.getTideCurYNorm(),
                MarineDataProvider.getTideMslNorm(),
                tideAccent, COL_TIDE_PAST, COL_TEAL_DIM, COL_DIVIDER, COL_WHITE
            );
        } else {
            dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(1);
            dc.drawLine(104, Y_TIDE_CURVE, 286, Y_TIDE_CURVE);
            dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
            var statusMsg = MarineDataProvider.isMarineInland() ? "NO SEA DATA" : "SYNCING TIDE";
            dc.drawText(cx, Y_TIDE_CURVE - 15, fBadge, statusMsg, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // Centered 20px tide readout: [▲/▼] + "HI 9:30" + optional " · 1.6m"
        var valPart = MarineDataProvider.getTideNextText();
        var rangeText = MarineDataProvider.getTideRangeText();
        var rangePart = rangeText.length() > 0 ? (" · " + rangeText) : "";
        var arrowW = 10;
        var gap1 = 7;
        var wVal = dc.getTextWidthInPixels(valPart, fStrip);
        var wRange = rangePart.length() > 0 ? dc.getTextWidthInPixels(rangePart, fStrip) : 0;
        var totalW = arrowW + gap1 + wVal + wRange;
        var startX = cx - (totalW / 2);

        MarineRenderer.drawTideArrow(dc, startX + (arrowW / 2), Y_TIDE_TEXT, rising, COL_CYAN, COL_SKY);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + arrowW + gap1, Y_TIDE_TEXT, fStrip, valPart, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        if (wRange > 0) {
            dc.setColor(COL_SOFT_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(startX + arrowW + gap1 + wVal, Y_TIDE_TEXT, fStrip, rangePart, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // Optional offline cache age badge ("6h".."72h")
        var staleAge = MarineDataProvider.getStaleAgeText();
        if (staleAge != null) {
            var pillX = 314;
            var pillW = 42;
            var pillH = 20;
            dc.setColor(COL_AMBER_DIM, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(pillX - (pillW / 2), Y_TIDE_TEXT - (pillH / 2), pillW, pillH, 10);
            dc.setColor(COL_AMBER, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(1);
            dc.drawRoundedRectangle(pillX - (pillW / 2), Y_TIDE_TEXT - (pillH / 2), pillW, pillH, 10);
            dc.drawText(pillX, Y_TIDE_TEXT, fBadge, staleAge, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(56, Y_DIV_TOP, 334, Y_DIV_TOP);
    }

    private function drawUpperMarineRow(
        dc as Dc,
        cx as Number,
        fVal28 as FontResource or Graphics.FontDefinition
    ) as Void {
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(cx, 114, cx, 156);

        // Left: 22px Wave icon + 28px "1.2m 8s"
        var wavesText = MarineDataProvider.getWavesText();
        var waveIconCol = MarineDataProvider.isWavesRough() ? COL_AMBER : COL_CYAN;
        var waveValCol = MarineDataProvider.isWavesRough() ? COL_AMBER : COL_WHITE;
        drawIconValueCentered(dc, 104, Y_UPPER_ROW, 22, 6, wavesText, fVal28, waveValCol, waveIconCol, 0, false);

        // Right: 22px Wind icon + 28px "14/22kt"
        var windText = MarineDataProvider.getWindText();
        var windIconCol = MarineDataProvider.isWindStrong() ? COL_AMBER : COL_CYAN;
        var windValCol = MarineDataProvider.isWindStrong() ? COL_AMBER : COL_WHITE;
        drawIconValueCentered(dc, 286, Y_UPPER_ROW, 22, 6, windText, fVal28, windValCol, windIconCol, 1, false);
    }

    private function drawCenterHero(
        dc as Dc,
        cx as Number,
        timeStr as String,
        fStrip as FontResource or Graphics.FontDefinition
    ) as Void {
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_CLOCK, Graphics.FONT_NUMBER_THAI_HOT, timeStr, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // 20px Date · Air Temp · [droplet] Rain %
        var leftStr = MarineDataProvider.getDateSubtitle() + " · " + MarineDataProvider.getTempText() + " ·";
        var rainStr = MarineDataProvider.getRainText();
        var wLeft = dc.getTextWidthInPixels(leftStr, fStrip);
        var wRain = dc.getTextWidthInPixels(rainStr, fStrip);
        var dropW = 11;
        var gap1 = 7;
        var gap2 = 5;
        var totalW = wLeft + gap1 + dropW + gap2 + wRain;
        var startX = cx - (totalW / 2);

        dc.setColor(COL_DATE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX, Y_DATE_STRIP, fStrip, leftStr, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        MarineRenderer.drawDropletIcon(dc, startX + wLeft + gap1 + (dropW / 2), Y_DATE_STRIP, COL_SKY);
        dc.setColor(COL_SKY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + wLeft + gap1 + dropW + gap2, Y_DATE_STRIP, fStrip, rainStr, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawLowerMarineRow(
        dc as Dc,
        cx as Number,
        fVal32 as FontResource or Graphics.FontDefinition
    ) as Void {
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(54, Y_DIV_BOT, 336, Y_DIV_BOT);
        dc.drawLine(cx, 286, cx, 334);

        // Left: 22px Barometer icon + 32px "1014" + trend triangle
        var pressText = MarineDataProvider.getPressText();
        var trend = MarineDataProvider.getPressTrend();
        var baroCol = trend < 0 ? COL_AMBER : COL_LABEL;
        var pressValCol = trend < 0 ? COL_AMBER : COL_WHITE;
        var wPress = dc.getTextWidthInPixels(pressText, fVal32);
        var iconW = 22;
        var gap1 = 6;
        var arrowW = trend != 0 ? 12 : 0;
        var gap2 = trend != 0 ? 6 : 0;
        var totalW = iconW + gap1 + wPress + gap2 + arrowW;
        var startX = 112 - (totalW / 2);

        MarineRenderer.drawBaroIcon(dc, startX, Y_LOWER_ROW, baroCol, trend < 0 ? COL_AMBER : COL_CYAN);
        dc.setColor(pressValCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + iconW + gap1, Y_LOWER_ROW, fVal32, pressText, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        if (trend != 0) {
            MarineRenderer.drawTrendArrow(dc, startX + iconW + gap1 + wPress + gap2 + 6, Y_LOWER_ROW, trend, COL_CYAN, COL_AMBER);
        }

        // Right: 22px Sunrise/Sunset icon + 32px "18:04"
        var sunText = MarineDataProvider.getSunText();
        var sunRising = MarineDataProvider.isSunRising();
        var sunIconCol = sunRising ? COL_AMBER : COL_CYAN;
        drawIconValueCentered(dc, 278, Y_LOWER_ROW, 22, 6, sunText, fVal32, COL_SOFT_WHITE, sunIconCol, 2, sunRising);
    }

    private function drawBottomSection(
        dc as Dc,
        cx as Number,
        cy as Number,
        fBadge as FontResource or Graphics.FontDefinition
    ) as Void {
        var battVal = MarineDataProvider.getBatteryVal();
        var battPct = MarineDataProvider.getBatteryPct();
        var battAccent = COL_CYAN;
        if (battVal <= 15) {
            battAccent = COL_RED;
        } else if (battVal <= 30) {
            battAccent = COL_AMBER;
        }

        MarineRenderer.drawBottomBatteryArc(
            dc, cx, cy, ARC_RADIUS,
            battPct, battAccent, COL_TRACK, COL_DIVIDER, false
        );

        // Compact 15px low-battery % warning only when <= 20%
        if (battVal <= 20) {
            dc.setColor(battAccent, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, 354, fBadge, MarineDataProvider.getBatteryText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }

    // Helper for icon + text centered cleanly in a column (iconKind: 0=wave, 1=wind, 2=sun)
    private function drawIconValueCentered(
        dc as Dc,
        centerX as Number,
        centerY as Number,
        iconW as Number,
        gap as Number,
        text as String,
        font as FontResource or Graphics.FontDefinition,
        textCol as Number,
        iconCol as Number,
        iconKind as Number,
        sunRising as Boolean
    ) as Void {
        var textW = dc.getTextWidthInPixels(text, font);
        var totalW = iconW + gap + textW;
        var startX = centerX - (totalW / 2);

        if (iconKind == 0) {
            MarineRenderer.drawWaveIcon(dc, startX, centerY, iconCol);
        } else if (iconKind == 1) {
            MarineRenderer.drawWindIcon(dc, startX, centerY, iconCol);
        } else {
            MarineRenderer.drawSunIcon(dc, startX, centerY, iconCol, sunRising);
        }

        dc.setColor(textCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + iconW + gap, centerY, font, text, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Medium AOD: Dimmed Tide target + Clock + Date + ultra-thin battery arc with 5x3 shift
    private function drawMediumAOD(
        dc as Dc,
        cx as Number,
        cy as Number,
        minute as Number,
        timeStr as String
    ) as Void {
        var fStrip = _fontStrip20 != null ? _fontStrip20 : Graphics.FONT_XTINY;

        var sx = (minute % 5) - 2;
        var sy = ((minute / 5) % 3) - 1;

        var rising = MarineDataProvider.isTideRising();
        var valPart = MarineDataProvider.getTideNextText();
        var arrowW = 10;
        var gap1 = 7;
        var wVal = dc.getTextWidthInPixels(valPart, fStrip);
        var totalW = arrowW + gap1 + wVal;
        var startX = cx + sx - (totalW / 2);

        MarineRenderer.drawTideArrow(dc, startX + (arrowW / 2), Y_TIDE_TEXT + sy, rising, AOD_CYAN, AOD_SKY);
        dc.setColor(AOD_TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + arrowW + gap1, Y_TIDE_TEXT + sy, fStrip, valPart, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(AOD_CLOCK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + sx, Y_CLOCK + sy, Graphics.FONT_NUMBER_THAI_HOT, timeStr, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(AOD_MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + sx, Y_DATE_STRIP + sy, fStrip, MarineDataProvider.getDateSubtitle(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        var battVal = MarineDataProvider.getBatteryVal();
        var battCol = AOD_CYAN;
        if (battVal <= 15) {
            battCol = AOD_RED;
        } else if (battVal <= 30) {
            battCol = AOD_AMBER;
        }
        MarineRenderer.drawBottomBatteryArc(
            dc, cx + sx, cy + sy, ARC_RADIUS,
            MarineDataProvider.getBatteryPct(),
            battCol, AOD_TRACK, COL_DIVIDER, true
        );
    }
}
