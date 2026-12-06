import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

class QuipuView extends WatchUi.WatchFace {

    // Palette — Awake
    private const COL_BG         = 0x000000;
    private const COL_WHITE      = 0xFFFFFF;
    private const COL_SOFT_WHITE = 0xD2D7DE;
    private const COL_LABEL      = 0x8A9099;
    private const COL_MUTED      = 0x5C626B;
    private const COL_DIVIDER    = 0x282D33;
    private const COL_TRACK      = 0x242A30;
    private const COL_ACCENT     = 0x2DD4BF; // Dive Cyan / Teal
    private const COL_ACCENT_DIM = 0x134E4A;
    private const COL_TEMP_BG    = 0x07211F;
    private const COL_WARN       = 0xF59E0B;
    private const COL_CRIT       = 0xEF4444;

    // Palette — Medium AOD (low luminance for <10% AMOLED burn-in safety)
    private const AOD_CLOCK      = 0x7A8088;
    private const AOD_TEXT       = 0x52575E;
    private const AOD_MUTED      = 0x3A3F45;
    private const AOD_ACCENT     = 0x1A6B63;

    // Layout geometry (390x390 round AMOLED)
    private const ARC_RADIUS     = 181;
    private const Y_TOP_LABEL    = 38;
    private const Y_TOP_VALUE    = 60;
    private const Y_ARC_PCT      = 70;
    private const Y_DIV_TOP      = 80;
    private const Y_UPPER_CENTER = 112;
    private const Y_CLOCK        = 185;
    private const Y_DATE         = 240;
    private const Y_LOWER_LABEL  = 264;
    private const Y_LOWER_VALUE  = 288;
    private const Y_DIV_BOT      = 316;
    private const Y_BATT         = 338;

    private var _isSleeping as Boolean = false;
    private var _fontMicro as FontResource?;
    private var _fontLabel as FontResource?;
    private var _fontValue as FontResource?;

    function initialize() {
        WatchFace.initialize();
    }

    function onLayout(dc as Dc) as Void {
        if (_fontMicro == null) {
            _fontMicro = WatchUi.loadResource(Rez.Fonts.FontMicro12) as FontResource;
        }
        if (_fontLabel == null) {
            _fontLabel = WatchUi.loadResource(Rez.Fonts.FontLabel15) as FontResource;
        }
        if (_fontValue == null) {
            _fontValue = WatchUi.loadResource(Rez.Fonts.FontValue23) as FontResource;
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
        // Short-circuit when AMOLED panel is turned off (Sleep Schedule / AOD disabled)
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

        var secStr = clockTime.sec.format("%02d");
        drawAwake(dc, cx, cy, timeStr, secStr);
    }

    private function drawAwake(
        dc as Dc,
        cx as Number,
        cy as Number,
        timeStr as String,
        secStr as String
    ) as Void {
        var fMicro = _fontMicro != null ? _fontMicro : Graphics.FONT_XTINY;
        var fLabel = _fontLabel != null ? _fontLabel : Graphics.FONT_XTINY;
        var fValue = _fontValue != null ? _fontValue : Graphics.FONT_TINY;

        drawTopSection(dc, cx, cy, fMicro, fValue);
        drawUpperRow(dc, cx, fMicro, fLabel, fValue);
        drawClockSection(dc, cx, timeStr, secStr, fMicro, fLabel);
        drawLowerRow(dc, cx, fMicro, fValue);
        drawBottomSection(dc, cx, cy, fLabel);
    }

    private function drawTopSection(
        dc as Dc,
        cx as Number,
        cy as Number,
        fMicro as FontResource or Graphics.FontDefinition,
        fValue as FontResource or Graphics.FontDefinition
    ) as Void {
        ArcRenderer.drawTopArc(
            dc, cx, cy, ARC_RADIUS,
            DataProvider.getStepsPct(),
            COL_ACCENT, COL_TRACK, COL_ACCENT_DIM
        );

        // Endpoint % labels tucked cleanly inside bezel & arc ticks
        dc.setColor(COL_MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(102, Y_ARC_PCT, fMicro, DataProvider.getStepsPctText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.drawText(288, Y_ARC_PCT, fMicro, "100%", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_TOP_LABEL, fMicro, "STEPS", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_TOP_VALUE, fValue, DataProvider.getStepsText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(64, Y_DIV_TOP, 326, Y_DIV_TOP);
    }

    private function drawUpperRow(
        dc as Dc,
        cx as Number,
        fMicro as FontResource or Graphics.FontDefinition,
        fLabel as FontResource or Graphics.FontDefinition,
        fValue as FontResource or Graphics.FontDefinition
    ) as Void {
        // Left: HR
        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(72, 98, fMicro, "HR", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(72, 120, fValue, DataProvider.getHeartRateText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Vertical dividers flanking weather trio
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(112, 90, 112, 134);
        dc.drawLine(278, 90, 278, 134);

        // Center: Symmetric Weather Trio (RAIN · [TEMP] · HUM)
        drawWeatherTrio(dc, cx, Y_UPPER_CENTER, fMicro, fLabel, false);

        // Right: KCAL
        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(318, 98, fMicro, "KCAL", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(318, 120, fValue, DataProvider.getCaloriesText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawClockSection(
        dc as Dc,
        cx as Number,
        timeStr as String,
        secStr as String,
        fMicro as FontResource or Graphics.FontDefinition,
        fLabel as FontResource or Graphics.FontDefinition
    ) as Void {
        // Left micro-cell: Wind in knots
        dc.setColor(COL_SOFT_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(42, 178, fLabel, DataProvider.getWindText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(42, 196, fMicro, "KNTS", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Center hero digital clock
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_CLOCK, Graphics.FONT_NUMBER_THAI_HOT, timeStr, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Right micro-cell: Seconds
        dc.setColor(COL_SOFT_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(348, 178, fLabel, secStr, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(348, 196, fMicro, "SEC", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Date subtitle row ("SAT 05 DEC") flanked by horizontal hairlines
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(46, Y_DATE, 132, Y_DATE);
        dc.drawLine(258, Y_DATE, 344, Y_DATE);
        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_DATE, fMicro, DataProvider.getDateSubtitle(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawLowerRow(
        dc as Dc,
        cx as Number,
        fMicro as FontResource or Graphics.FontDefinition,
        fValue as FontResource or Graphics.FontDefinition
    ) as Void {
        dc.setColor(COL_DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(142, 256, 142, 306);
        dc.drawLine(248, 256, 248, 306);

        // Left: ENERGY (Body Battery)
        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(90, Y_LOWER_LABEL, fMicro, "ENERGY", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(90, Y_LOWER_VALUE, fValue, DataProvider.getEnergyText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Center: PRESS (hPa + dynamically centered trend arrow)
        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Y_LOWER_LABEL, fMicro, "PRESS", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        var pressText = DataProvider.getPressText();
        var trend = DataProvider.getPressTrend();
        if (trend != 0) {
            var textW = dc.getTextWidthInPixels(pressText, fValue);
            var arrowGap = 6;
            var arrowW = 8;
            var totalW = textW + arrowGap + arrowW;
            var textCenterX = cx - (totalW / 2) + (textW / 2);
            var arrowCenterX = cx + (totalW / 2) - (arrowW / 2);
            dc.drawText(textCenterX, Y_LOWER_VALUE, fValue, pressText, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            drawTrendArrow(dc, arrowCenterX, Y_LOWER_VALUE, trend);
        } else {
            dc.drawText(cx, Y_LOWER_VALUE, fValue, pressText, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // Right: SUNRISE / SUNSET
        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.drawText(300, Y_LOWER_LABEL, fMicro, DataProvider.getSunLabel(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COL_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(300, Y_LOWER_VALUE, fValue, DataProvider.getSunText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawBottomSection(
        dc as Dc,
        cx as Number,
        cy as Number,
        fLabel as FontResource or Graphics.FontDefinition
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

        drawBatteryIndicator(dc, cx, Y_BATT, DataProvider.getBatteryText(), battPct, fLabel, COL_SOFT_WHITE, battAccent);
        ArcRenderer.drawBottomArc(
            dc, cx, cy, ARC_RADIUS,
            battPct,
            battAccent, COL_TRACK, battGlow
        );
    }

    // Medium AOD: same exact coordinates (dimmed in place) + 5x3 pixel shift for AMOLED burn-in safety
    private function drawMediumAOD(
        dc as Dc,
        cx as Number,
        minute as Number,
        timeStr as String
    ) as Void {
        var fMicro = _fontMicro != null ? _fontMicro : Graphics.FONT_XTINY;
        var fLabel = _fontLabel != null ? _fontLabel : Graphics.FONT_XTINY;

        var sx = (minute % 5) - 2;
        var sy = ((minute / 5) % 3) - 1;

        drawWeatherTrio(dc, cx + sx, Y_UPPER_CENTER + sy, fMicro, fLabel, true);

        dc.setColor(AOD_CLOCK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + sx, Y_CLOCK + sy, Graphics.FONT_NUMBER_THAI_HOT, timeStr, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(AOD_MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + sx, Y_DATE + sy, fMicro, DataProvider.getDateSubtitle(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(AOD_TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + sx, Y_BATT + sy, fLabel, DataProvider.getBatteryText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Symmetric Weather Trio: RAIN (left) · [TEMP] (center cyan box) · HUM (right)
    private function drawWeatherTrio(
        dc as Dc,
        cx as Number,
        cy as Number,
        fMicro as FontResource or Graphics.FontDefinition,
        fLabel as FontResource or Graphics.FontDefinition,
        isAOD as Boolean
    ) as Void {
        var sideValCol = isAOD ? AOD_MUTED : COL_LABEL;
        var sideLblCol = isAOD ? AOD_MUTED : COL_MUTED;
        var centerValCol = isAOD ? AOD_TEXT : COL_WHITE;
        var centerLblCol = isAOD ? AOD_ACCENT : COL_ACCENT;
        var boxBorder = isAOD ? AOD_ACCENT : COL_ACCENT;

        // Left: RAIN
        dc.setColor(sideValCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - 54, cy - 8, fLabel, DataProvider.getRainText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(sideLblCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - 54, cy + 11, fMicro, "RAIN", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Center: TEMP in cyan pill box
        var bw = 50;
        var bh = 44;
        var bx = cx - (bw / 2);
        var by = cy - (bh / 2);
        if (!isAOD) {
            dc.setColor(COL_TEMP_BG, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(bx, by, bw, bh, 6);
        }
        dc.setColor(boxBorder, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawRoundedRectangle(bx, by, bw, bh, 6);

        dc.setColor(centerValCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, cy - 8, fLabel, DataProvider.getTempText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(centerLblCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, cy + 11, fMicro, "TEMP", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Right: HUM
        dc.setColor(sideValCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + 54, cy - 8, fLabel, DataProvider.getHumText(), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(sideLblCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + 54, cy + 11, fMicro, "HUM", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawTrendArrow(dc as Dc, x as Number, y as Number, trend as Number) as Void {
        if (trend > 0) {
            dc.setColor(COL_ACCENT, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y - 5], [x - 4, y + 3], [x + 4, y + 3]]);
        } else if (trend < 0) {
            dc.setColor(COL_WARN, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y + 5], [x - 4, y - 3], [x + 4, y - 3]]);
        }
    }

    private function drawBatteryIndicator(
        dc as Dc,
        cx as Number,
        cy as Number,
        text as String,
        pct as Float,
        fLabel as FontResource or Graphics.FontDefinition,
        textColor as Number,
        fillColor as Number
    ) as Void {
        var iconX = cx - 34;
        var iconY = cy - 5;
        var iconW = 18;
        var iconH = 10;

        dc.setColor(COL_LABEL, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawRoundedRectangle(iconX, iconY, iconW, iconH, 2);
        dc.fillRectangle(iconX + iconW, iconY + 3, 2, 4);

        var fillW = Math.round((iconW - 4).toFloat() * pct).toNumber();
        if (fillW > 0) {
            dc.setColor(fillColor, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(iconX + 2, iconY + 2, fillW, iconH - 4);
        }

        dc.setColor(textColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + 12, cy, fLabel, text, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
