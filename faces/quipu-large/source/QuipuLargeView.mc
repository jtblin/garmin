import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

class QuipuLargeView extends WatchUi.WatchFace {

    // Palette — Awake (brighter labels for 1.2" wrist legibility)
    private const COL_BG         = 0x000000;
    private const COL_WHITE      = 0xFFFFFF;
    private const COL_SOFT_WHITE = 0xDCE1E8;
    private const COL_LABEL      = 0x9CA3AF;
    private const COL_DATE       = 0xB8C0CC;
    private const COL_DIVIDER    = 0x2A3038;
    private const COL_TRACK      = 0x242A30;
    private const COL_ACCENT     = 0x2DD4BF; // Dive Cyan / Teal
    private const COL_ACCENT_DIM = 0x134E4A;
    private const COL_WARN       = 0xF59E0B;
    private const COL_CRIT       = 0xEF4444;

    // Palette — Medium AOD (low luminance for <10% AMOLED burn-in safety)
    private const AOD_CLOCK      = 0x7A8088;
    private const AOD_TEXT       = 0x565C64;
    private const AOD_MUTED      = 0x424850;
    private const AOD_ACCENT     = 0x1A6B63;

    // Layout geometry (390x390 round AMOLED)
    private const ARC_RADIUS     = 182;
    private const Y_TOP_LABEL    = 35;
    private const Y_TOP_VALUE    = 60;
    private const Y_DIV_TOP      = 80;
    private const Y_UPPER_LABEL  = 98;
    private const Y_UPPER_VALUE  = 125;
    private const Y_CLOCK        = 191;
    private const Y_DATE         = 244;
    private const Y_LOWER_LABEL  = 271;
    private const Y_LOWER_VALUE  = 299;
    private const Y_DIV_BOT      = 325;
    private const Y_BATT         = 345;

    private var _isSleeping as Boolean = false;
    private var _fontLabel as FontResource?;
    private var _fontDate as FontResource?;
    private var _fontValue as FontResource?;

    function initialize() {
        WatchFace.initialize();
    }

    function onLayout(dc as Dc) as Void {
        if (_fontLabel == null) {
            _fontLabel = WatchUi.loadResource(Rez.Fonts.FontLabel16) as FontResource;
        }
        if (_fontDate == null) {
            _fontDate = WatchUi.loadResource(Rez.Fonts.FontDate18) as FontResource;
        }
        if (_fontValue == null) {
            _fontValue = WatchUi.loadResource(Rez.Fonts.FontValue28) as FontResource;
        }
        ArcRenderer.init(dc.getWidth() / 2, dc.getHeight() / 2, ARC_RADIUS);
    }

    function onShow() as Void {
        DataProvider.invalidateCache();
    }

    function onHide() as Void {
    }

    function onEnterSleep() as Void {
        _isSleeping = true;
        WatchUi.requestUpdate();
    }

    function onExitSleep() as Void {
        _isSleeping = false;
        DataProvider.invalidateCache();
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
        DataProvider.refreshDateIfNeeded(now);
        DataProvider.refreshMediumIfNeeded(nowSec);
        DataProvider.refreshSlowIfNeeded(nowSec);

        var clockTime = System.getClockTime();
        var timeStr = DataProvider.formatClockTime(clockTime.hour, clockTime.min);

        if (_isSleeping) {
            drawMediumAOD(dc, cx, clockTime.min, timeStr);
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
        var fLabel = _fontLabel != null ? _fontLabel : Graphics.FONT_XTINY;
        var fDate = _fontDate != null ? _fontDate : Graphics.FONT_XTINY;
        var fValue = _fontValue != null ? _fontValue : Graphics.FONT_SMALL;

        drawTopSection(dc, cx, cy, fLabel, fValue);
        drawUpperRow(dc, cx, fLabel, fValue);
        drawClockSection(dc, cx, timeStr, fDate);
        drawLowerRow(dc, cx, fLabel, fValue);
        drawBottomSection(dc, cx, cy, fDate);
    }

    private function drawTopSection(
        dc as Dc,
        cx as Number,
        cy as Number,
        fLabel as FontResource or Graphics.FontDefinition,
        fValue as FontResource or Graphics.FontDefinition
    ) as Void {
        ArcRenderer.drawTopArc(
            dc, cx, cy, ARC_RADIUS,
            DataProvider.getStepsPct(),
            COL_ACCENT, COL_TRACK, COL_ACCENT_DIM
        );

        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_TOP_LABEL, fLabel, "STEPS", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_TOP_VALUE, fValue, DataProvider.getStepsText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(58, Y_DIV_TOP, 332, Y_DIV_TOP);
    }

    private function drawUpperRow(
        dc as Dc,
        cx as Number,
        fLabel as FontResource or Graphics.FontDefinition,
        fValue as FontResource or Graphics.FontDefinition
    ) as Void {
        // Left: HR
        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(80, Y_UPPER_LABEL, fLabel, "HR", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(80, Y_UPPER_VALUE, fValue, DataProvider.getHeartRateText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Vertical dividers flanking TEMP pill
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(132, 90, 132, 142);
        dc.drawLine(258, 90, 258, 142);

        // Center: TEMP (clean, no selector box)
        drawTempMetric(dc, cx, Y_UPPER_LABEL, Y_UPPER_VALUE, fLabel, fValue, false);

        // Right: RAIN %
        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(310, Y_UPPER_LABEL, fLabel, "RAIN", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(310, Y_UPPER_VALUE, fValue, DataProvider.getRainText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawTempMetric(
        dc as Dc,
        cx as Number,
        yLabel as Number,
        yValue as Number,
        fLabel as FontResource or Graphics.FontDefinition,
        fValue as FontResource or Graphics.FontDefinition,
        isAOD as Boolean
    ) as Void {
        dc.setColor(isAOD ? AOD_ACCENT : COL_ACCENT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, yLabel, fLabel, "TEMP", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(isAOD ? AOD_TEXT : COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, yValue, fValue, DataProvider.getTempText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawClockSection(
        dc as Dc,
        cx as Number,
        timeStr as String,
        fDate as FontResource or Graphics.FontDefinition
    ) as Void {
        // Full-width hero clock
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_CLOCK, Graphics.FONT_NUMBER_THAI_HOT, timeStr, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Date subtitle ("SUN 06 DEC") with horizontal hairlines
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(40, Y_DATE, 122, Y_DATE);
        dc.drawLine(268, Y_DATE, 350, Y_DATE);
        dc.setColor(COL_DATE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_DATE, fDate, DataProvider.getDateSubtitle(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawLowerRow(
        dc as Dc,
        cx as Number,
        fLabel as FontResource or Graphics.FontDefinition,
        fValue as FontResource or Graphics.FontDefinition
    ) as Void {
        // Single center vertical divider for 2 wide columns
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(cx, 262, cx, 316);

        // Left: PRESS (hPa + dynamically centered trend triangle)
        var leftX = 116;
        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(leftX, Y_LOWER_LABEL, fLabel, "PRESS", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        var pressText = DataProvider.getPressText();
        var trend = DataProvider.getPressTrend();
        if (trend != 0) {
            var textW = dc.getTextWidthInPixels(pressText, fValue);
            var arrowGap = 7;
            var arrowW = 10;
            var totalW = textW + arrowGap + arrowW;
            var textCenterX = leftX - (totalW / 2) + (textW / 2);
            var arrowCenterX = leftX + (totalW / 2) - (arrowW / 2);
            dc.drawText(textCenterX, Y_LOWER_VALUE, fValue, pressText, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            drawTrendArrow(dc, arrowCenterX, Y_LOWER_VALUE, trend);
        } else {
            dc.drawText(leftX, Y_LOWER_VALUE, fValue, pressText, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // Right: SUNRISE / SUNSET
        var rightX = 274;
        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(rightX, Y_LOWER_LABEL, fLabel, DataProvider.getSunLabel(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(rightX, Y_LOWER_VALUE, fValue, DataProvider.getSunText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawBottomSection(
        dc as Dc,
        cx as Number,
        cy as Number,
        fDate as FontResource or Graphics.FontDefinition
    ) as Void {
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(86, Y_DIV_BOT, 304, Y_DIV_BOT);

        var battVal = DataProvider.getBatteryVal();
        var battPct = DataProvider.getBatteryPct();
        var battAccent = COL_ACCENT;
        var battGlow = COL_ACCENT_DIM;
        if (battVal <= 15) {
            battAccent = COL_CRIT;
            battGlow = 0x5C1919;
        } else if (battVal <= 30) {
            battAccent = COL_WARN;
            battGlow = 0x5C3B07;
        }

        drawBatteryIndicator(dc, cx, Y_BATT, DataProvider.getBatteryText(), battPct, fDate, COL_SOFT_WHITE, battAccent);
        ArcRenderer.drawBottomArc(
            dc, cx, cy, ARC_RADIUS,
            battPct,
            battAccent, COL_TRACK, battGlow
        );
    }

    // Medium AOD: Dimmed TEMP + Clock + Date + Battery in place with 5x3 per-minute pixel shift
    private function drawMediumAOD(
        dc as Dc,
        cx as Number,
        minute as Number,
        timeStr as String
    ) as Void {
        var fLabel = _fontLabel != null ? _fontLabel : Graphics.FONT_XTINY;
        var fDate = _fontDate != null ? _fontDate : Graphics.FONT_XTINY;
        var fValue = _fontValue != null ? _fontValue : Graphics.FONT_SMALL;

        var sx = (minute % 5) - 2;
        var sy = ((minute / 5) % 3) - 1;

        drawTempMetric(dc, cx + sx, Y_UPPER_LABEL + sy, Y_UPPER_VALUE + sy, fLabel, fValue, true);

        dc.setColor(AOD_CLOCK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + sx, Y_CLOCK + sy, Graphics.FONT_NUMBER_THAI_HOT, timeStr, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(AOD_MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + sx, Y_DATE + sy, fDate, DataProvider.getDateSubtitle(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(AOD_TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + sx, Y_BATT + sy, fDate, DataProvider.getBatteryText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawTrendArrow(dc as Dc, x as Number, y as Number, trend as Number) as Void {
        if (trend > 0) {
            dc.setColor(COL_ACCENT, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y - 6], [x - 5, y + 4], [x + 5, y + 4]]);
        } else if (trend < 0) {
            dc.setColor(COL_WARN, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y + 6], [x - 5, y - 4], [x + 5, y - 4]]);
        }
    }

    private function drawBatteryIndicator(
        dc as Dc,
        cx as Number,
        cy as Number,
        text as String,
        pct as Float,
        fDate as FontResource or Graphics.FontDefinition,
        textColor as Number,
        fillColor as Number
    ) as Void {
        var iconX = cx - 40;
        var iconY = cy - 6;
        var iconW = 22;
        var iconH = 12;

        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawRoundedRectangle(iconX, iconY, iconW, iconH, 2);
        dc.fillRectangle(iconX + iconW, iconY + 3, 2, 6);

        var fillW = Math.round((iconW - 4).toFloat() * pct).toNumber();
        if (fillW > 0) {
            dc.setColor(fillColor, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(iconX + 2, iconY + 2, fillW, iconH - 4);
        }

        dc.setColor(textColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + 15, cy, fDate, text, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
