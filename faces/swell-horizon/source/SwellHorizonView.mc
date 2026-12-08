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

    // Layout coordinates (390x390 round AMOLED — Variant A2)
    private const ARC_RADIUS     = 182;
    private const Y_TIDE_CURVE   = 52;
    private const Y_TIDE_TEXT    = 83;
    private const Y_DIV_TOP      = 102;
    private const Y_UPPER_ROW    = 132;
    private const Y_CLOCK        = 192;
    private const Y_DATE_STRIP   = 244;
    private const Y_DIV_BOT      = 261;
    private const Y_LOWER_ROW    = 287;
    private const Y_COMPASS      = 338;
    private const COMPASS_R      = 23;

    private var _isSleeping as Boolean = false;
    private var _fontVal26 as FontResource?;
    private var _fontStrip17 as FontResource?;
    private var _fontTiny12 as FontResource?;

    function initialize() {
        WatchFace.initialize();
    }

    function onLayout(dc as Dc) as Void {
        if (_fontVal26 == null) {
            _fontVal26 = WatchUi.loadResource(Rez.Fonts.FontVal26) as FontResource;
        }
        if (_fontStrip17 == null) {
            _fontStrip17 = WatchUi.loadResource(Rez.Fonts.FontStrip17) as FontResource;
        }
        if (_fontTiny12 == null) {
            _fontTiny12 = WatchUi.loadResource(Rez.Fonts.FontTiny12) as FontResource;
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
        var fVal = _fontVal26 != null ? _fontVal26 : Graphics.FONT_SMALL;
        var fStrip = _fontStrip17 != null ? _fontStrip17 : Graphics.FONT_XTINY;
        var fTiny = _fontTiny12 != null ? _fontTiny12 : Graphics.FONT_XTINY;

        drawTopTideSection(dc, cx, fStrip, fTiny);
        drawUpperMarineRow(dc, cx, fVal);
        drawCenterHero(dc, cx, timeStr, fStrip);
        drawLowerMarineRow(dc, cx, fVal);
        drawBottomSection(dc, cx, cy, fTiny);
    }

    private function drawTopTideSection(
        dc as Dc,
        cx as Number,
        fStrip as FontResource or Graphics.FontDefinition,
        fTiny as FontResource or Graphics.FontDefinition
    ) as Void {
        var rising = MarineDataProvider.isTideRising();
        var tideAccent = rising ? COL_CYAN : COL_SKY;

        if (MarineDataProvider.hasTideCurve()) {
            MarineRenderer.drawTideCurve(
                dc, 96, 264, Y_TIDE_CURVE, 15,
                MarineDataProvider.getTideNormPts(),
                MarineDataProvider.getTideCurFrac(),
                MarineDataProvider.getTideCurYNorm(),
                MarineDataProvider.getTideMslNorm(),
                tideAccent, COL_TEAL_DIM, COL_TRACK, COL_DIVIDER, COL_LABEL,
                MarineDataProvider.getTideRangeText(), fTiny
            );
        } else {
            dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(1);
            dc.drawLine(112, Y_TIDE_CURVE, 278, Y_TIDE_CURVE);
            dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
            var statusMsg = MarineDataProvider.isMarineInland() ? "NO SEA DATA" : "SYNCING TIDE";
            dc.drawText(cx, Y_TIDE_CURVE - 14, fTiny, statusMsg, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // Centered: "TIDE" + [▲/▼] + "HI 14:20"
        var labelPart = "TIDE";
        var valPart = MarineDataProvider.getTideNextText();
        var wLabel = dc.getTextWidthInPixels(labelPart, fStrip);
        var wVal = dc.getTextWidthInPixels(valPart, fStrip);
        var arrowW = 10;
        var gap1 = 5;
        var gap2 = 6;
        var totalW = wLabel + gap1 + arrowW + gap2 + wVal;
        var startX = cx - (totalW / 2);

        dc.setColor(tideAccent, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX, Y_TIDE_TEXT, fStrip, labelPart, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        MarineRenderer.drawTideArrow(dc, startX + wLabel + gap1 + (arrowW / 2), Y_TIDE_TEXT, rising, COL_CYAN, COL_SKY);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + wLabel + gap1 + arrowW + gap2, Y_TIDE_TEXT, fStrip, valPart, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        // Optional offline cache age badge ("6h".."72h")
        var staleAge = MarineDataProvider.getStaleAgeText();
        if (staleAge != null) {
            var pillX = 294;
            var pillW = 36;
            var pillH = 18;
            dc.setColor(COL_AMBER_DIM, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(pillX - (pillW / 2), Y_TIDE_TEXT - (pillH / 2), pillW, pillH, 9);
            dc.setColor(COL_AMBER, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(1);
            dc.drawRoundedRectangle(pillX - (pillW / 2), Y_TIDE_TEXT - (pillH / 2), pillW, pillH, 9);
            dc.drawText(pillX, Y_TIDE_TEXT, fTiny, staleAge, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(56, Y_DIV_TOP, 334, Y_DIV_TOP);
    }

    private function drawUpperMarineRow(
        dc as Dc,
        cx as Number,
        fVal as FontResource or Graphics.FontDefinition
    ) as Void {
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(cx, 112, cx, 148);

        // Left: Wave icon + "1.2m 8s"
        var wavesText = MarineDataProvider.getWavesText();
        var waveIconCol = MarineDataProvider.isWavesRough() ? COL_AMBER : COL_CYAN;
        var waveValCol = MarineDataProvider.isWavesRough() ? COL_AMBER : COL_WHITE;
        drawIconValueCentered(dc, 114, Y_UPPER_ROW, 18, 6, wavesText, fVal, waveValCol, waveIconCol, 0, false);

        // Right: Wind icon + "14/22kt"
        var windText = MarineDataProvider.getWindText();
        var windIconCol = MarineDataProvider.isWindStrong() ? COL_AMBER : COL_CYAN;
        var windValCol = MarineDataProvider.isWindStrong() ? COL_AMBER : COL_WHITE;
        drawIconValueCentered(dc, 278, Y_UPPER_ROW, 18, 6, windText, fVal, windValCol, windIconCol, 1, false);
    }

    private function drawCenterHero(
        dc as Dc,
        cx as Number,
        timeStr as String,
        fStrip as FontResource or Graphics.FontDefinition
    ) as Void {
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_CLOCK, Graphics.FONT_NUMBER_THAI_HOT, timeStr, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Date · Air Temp · [droplet] Rain %
        var leftStr = MarineDataProvider.getDateSubtitle() + " · " + MarineDataProvider.getTempText() + " ·";
        var rainStr = MarineDataProvider.getRainText();
        var wLeft = dc.getTextWidthInPixels(leftStr, fStrip);
        var wRain = dc.getTextWidthInPixels(rainStr, fStrip);
        var dropW = 9;
        var gap1 = 6;
        var gap2 = 4;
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
        fVal as FontResource or Graphics.FontDefinition
    ) as Void {
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(54, Y_DIV_BOT, 336, Y_DIV_BOT);
        dc.drawLine(cx, 269, cx, 305);

        // Left: Barometer icon + "1014" + trend triangle
        var pressText = MarineDataProvider.getPressText();
        var trend = MarineDataProvider.getPressTrend();
        var baroCol = trend < 0 ? COL_AMBER : COL_LABEL;
        var pressValCol = trend < 0 ? COL_AMBER : COL_WHITE;
        var wPress = dc.getTextWidthInPixels(pressText, fVal);
        var iconW = 18;
        var gap1 = 6;
        var arrowW = trend != 0 ? 10 : 0;
        var gap2 = trend != 0 ? 6 : 0;
        var totalW = iconW + gap1 + wPress + gap2 + arrowW;
        var startX = 114 - (totalW / 2);

        MarineRenderer.drawBaroIcon(dc, startX, Y_LOWER_ROW, baroCol, trend < 0 ? COL_AMBER : COL_CYAN);
        dc.setColor(pressValCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + iconW + gap1, Y_LOWER_ROW, fVal, pressText, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        if (trend != 0) {
            MarineRenderer.drawTrendArrow(dc, startX + iconW + gap1 + wPress + gap2 + 5, Y_LOWER_ROW, trend, COL_CYAN, COL_AMBER);
        }

        // Right: Sunrise/Sunset icon + "18:04"
        var sunText = MarineDataProvider.getSunText();
        var sunRising = MarineDataProvider.isSunRising();
        var sunIconCol = sunRising ? COL_AMBER : COL_CYAN;
        drawIconValueCentered(dc, 276, Y_LOWER_ROW, 18, 6, sunText, fVal, COL_SOFT_WHITE, sunIconCol, 2, sunRising);
    }

    private function drawBottomSection(
        dc as Dc,
        cx as Number,
        cy as Number,
        fTiny as FontResource or Graphics.FontDefinition
    ) as Void {
        var windCol = MarineDataProvider.isWindStrong() ? COL_AMBER : COL_CYAN;
        MarineRenderer.drawCompassRose(
            dc, cx, Y_COMPASS, COMPASS_R,
            MarineDataProvider.getWindDeg(),
            MarineDataProvider.getSwellDeg(),
            windCol, COL_SKY, COL_DIVIDER, COL_LABEL, COL_WHITE, COL_BG, fTiny
        );

        // Wind & Swell cardinal tags flanking the compass rose
        var windCard = MarineDataProvider.getWindCardinal();
        var swellCard = MarineDataProvider.getSwellCardinal();
        dc.setColor(windCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - COMPASS_R - 10, Y_COMPASS, fTiny, windCard, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_SKY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + COMPASS_R + 10, Y_COMPASS, fTiny, swellCard, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        // Arc-only bottom battery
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

        // Compact low-battery % warning only when <= 20%
        if (battVal <= 20) {
            dc.setColor(battAccent, Graphics.COLOR_TRANSPARENT);
            dc.drawText(264, 355, fTiny, MarineDataProvider.getBatteryText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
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
        var fStrip = _fontStrip17 != null ? _fontStrip17 : Graphics.FONT_XTINY;

        var sx = (minute % 5) - 2;
        var sy = ((minute / 5) % 3) - 1;

        var rising = MarineDataProvider.isTideRising();
        var tideCol = rising ? AOD_CYAN : AOD_SKY;
        var labelPart = "TIDE";
        var valPart = MarineDataProvider.getTideNextText();
        var wLabel = dc.getTextWidthInPixels(labelPart, fStrip);
        var wVal = dc.getTextWidthInPixels(valPart, fStrip);
        var totalW = wLabel + 5 + 10 + 6 + wVal;
        var startX = cx + sx - (totalW / 2);

        dc.setColor(tideCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX, Y_TIDE_TEXT + sy, fStrip, labelPart, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        MarineRenderer.drawTideArrow(dc, startX + wLabel + 10, Y_TIDE_TEXT + sy, rising, AOD_CYAN, AOD_SKY);
        dc.setColor(AOD_TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + wLabel + 21, Y_TIDE_TEXT + sy, fStrip, valPart, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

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
