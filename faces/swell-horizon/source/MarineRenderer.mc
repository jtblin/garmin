import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.WatchUi;

module MarineRenderer {

    const BATT_START_DEG = 228;
    const BATT_END_DEG   = 312;
    const BATT_SWEEP_DEG = 84.0;

    var _battTicks as Array<Array<Number> > = [] as Array<Array<Number> >;
    var _initRadius as Number = -1;

    function init(cx as Number, cy as Number, radius as Number) as Void {
        if (_initRadius == radius && _battTicks.size() > 0) {
            return;
        }
        _initRadius = radius;
        _battTicks = [] as Array<Array<Number> >;
        var angles = [228, 270, 312] as Array<Number>;
        var rIn = radius - 11;
        var rOut = radius - 7;
        for (var i = 0; i < angles.size(); i++) {
            var rad = Math.toRadians(angles[i].toFloat());
            var cosV = Math.cos(rad);
            var sinV = Math.sin(rad);
            _battTicks.add([
                cx + Math.round(cosV * rIn).toNumber(),
                cy - Math.round(sinV * rIn).toNumber(),
                cx + Math.round(cosV * rOut).toNumber(),
                cy - Math.round(sinV * rOut).toNumber()
            ] as Array<Number>);
        }
    }

    function drawTideCurve(
        dc as Dc,
        xLeft as Number,
        xRight as Number,
        yMid as Number,
        amp as Number,
        normPts as Array<Float>,
        curFrac as Float,
        curYNorm as Float,
        mslNorm as Float,
        accentCol as Number,
        pastCol as Number,
        glowCol as Number,
        divCol as Number,
        whiteCol as Number
    ) as Void {
        var w = (xRight - xLeft).toFloat();
        var yBot = (yMid + amp).toFloat();
        var hSpan = (amp * 2).toFloat();

        // Dashed MSL baseline
        var yMsl = Math.round(yBot - mslNorm * hSpan).toNumber();
        dc.setColor(divCol, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        var dx = xLeft;
        while (dx < xRight) {
            var segEnd = dx + 4;
            if (segEnd > xRight) { segEnd = xRight; }
            dc.drawLine(dx, yMsl, segEnd, yMsl);
            dx += 8;
        }

        var count = normPts.size();
        if (count < 2) {
            return;
        }

        // Sub-pixel floating coordinates for smooth anti-aliased fillPolygon ribbons
        var xs = [] as Array<Float>;
        var ys = [] as Array<Float>;
        var xLeftF = xLeft.toFloat();
        for (var i = 0; i < count; i++) {
            var u = i.toFloat() / (count - 1).toFloat();
            xs.add(xLeftF + u * w);
            ys.add(yBot - normPts[i] * hSpan);
        }

        // Full 12h curve in readable muted sea-teal so past hours remain crisp in sunlight
        var pastPoly = buildSmoothRibbon(xs, ys, 1.5f);
        if (pastPoly.size() >= 4) {
            dc.setColor(pastCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon(pastPoly);
            dc.fillCircle(Math.round(xs[0]).toNumber(), Math.round(ys[0]).toNumber(), 1);
            dc.fillCircle(Math.round(xs[count - 1]).toNumber(), Math.round(ys[count - 1]).toNumber(), 1);
        }

        // Bright future segment (NOW -> +9h) overlaid cleanly from (curX, curY)
        var clampedF = curFrac < 0.0 ? 0.0 : (curFrac > 1.0 ? 1.0 : curFrac);
        var curX = xLeftF + clampedF * w;
        var curY = yBot - curYNorm * hSpan;

        var futX = [curX] as Array<Float>;
        var futY = [curY] as Array<Float>;
        for (var i = 0; i < count; i++) {
            var u = i.toFloat() / (count - 1).toFloat();
            if (u > clampedF + 0.005f) {
                futX.add(xs[i]);
                futY.add(ys[i]);
            }
        }

        if (futX.size() >= 2) {
            var futurePoly = buildSmoothRibbon(futX, futY, 1.8f);
            if (futurePoly.size() >= 4) {
                dc.setColor(accentCol, Graphics.COLOR_TRANSPARENT);
                dc.fillPolygon(futurePoly);
                var lastIdx = futX.size() - 1;
                dc.fillCircle(Math.round(futX[lastIdx]).toNumber(), Math.round(futY[lastIdx]).toNumber(), 2);
            }
        }

        // High-contrast NOW marker (glow halo + accent ring + bold white core)
        var dotX = Math.round(curX).toNumber();
        var dotY = Math.round(curY).toNumber();
        dc.setColor(glowCol, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(dotX, dotY, 7);
        dc.setColor(accentCol, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(dotX, dotY, 5);
        dc.setColor(whiteCol, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(dotX, dotY, 3);
        dc.setPenWidth(1);
    }

    function buildSmoothRibbon(xs as Array<Float>, ys as Array<Float>, halfW as Float) as Array<Graphics.Point2D> {
        var n = xs.size();
        var topPts = [] as Array<Graphics.Point2D>;
        var botPts = [] as Array<Graphics.Point2D>;
        for (var i = 0; i < n; i++) {
            var iPrev = i > 0 ? i - 1 : 0;
            var iNext = (i + 1 < n) ? i + 1 : n - 1;
            var dx = xs[iNext] - xs[iPrev];
            var dy = ys[iNext] - ys[iPrev];
            var segLen = Math.sqrt(dx * dx + dy * dy).toFloat();
            var nx = 0.0f;
            var ny = -1.0f;
            if (segLen > 0.001f) {
                nx = -dy / segLen;
                ny = dx / segLen;
            }
            var x = xs[i];
            var y = ys[i];
            topPts.add([x + nx * halfW, y + ny * halfW] as Graphics.Point2D);
            botPts.add([x - nx * halfW, y - ny * halfW] as Graphics.Point2D);
        }

        var poly = [] as Array<Graphics.Point2D>;
        for (var i = 0; i < n; i++) {
            poly.add(topPts[i]);
        }
        for (var i = n - 1; i >= 0; i--) {
            poly.add(botPts[i]);
        }
        return poly;
    }

    function drawWaveIcon(dc as Dc, x as Number, y as Number, col as Number) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        // Two crisp stacked wave crests (22x14 centered at y)
        for (var row = 0; row < 2; row++) {
            var baseY = y - 4 + row * 7;
            dc.drawLine(x, baseY + 3, x + 5, baseY - 2);
            dc.drawLine(x + 5, baseY - 2, x + 11, baseY + 3);
            dc.drawLine(x + 11, baseY + 3, x + 16, baseY - 2);
            dc.drawLine(x + 16, baseY - 2, x + 21, baseY + 3);
        }
        dc.setPenWidth(1);
    }

    function drawWindIcon(dc as Dc, x as Number, y as Number, col as Number) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        // 22x16 airflow lines with curled tips
        dc.drawLine(x, y - 5, x + 16, y - 5);
        dc.drawArc(x + 16, y - 7, 2, Graphics.ARC_COUNTER_CLOCKWISE, 270, 90);
        dc.drawLine(x, y, x + 21, y);
        dc.drawLine(x + 3, y + 5, x + 15, y + 5);
        dc.drawArc(x + 15, y + 7, 2, Graphics.ARC_CLOCKWISE, 90, 270);
        dc.setPenWidth(1);
    }

    function drawBaroIcon(dc as Dc, x as Number, y as Number, col as Number, needleCol as Number) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        // 22x16 barometer arch + needle + pivot
        dc.drawArc(x + 11, y + 5, 10, Graphics.ARC_CLOCKWISE, 180, 0);
        dc.setColor(needleCol, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(x + 11, y + 5, x + 17, y - 2);
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + 11, y + 5, 2);
        dc.setPenWidth(1);
    }

    function drawSunIcon(dc as Dc, x as Number, y as Number, col as Number, isRising as Boolean) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        // Up/down chevron
        if (isRising) {
            dc.drawLine(x + 7, y - 5, x + 11, y - 9);
            dc.drawLine(x + 11, y - 9, x + 15, y - 5);
        } else {
            dc.drawLine(x + 7, y - 9, x + 11, y - 5);
            dc.drawLine(x + 11, y - 5, x + 15, y - 9);
        }
        // Half sun + horizon (22x16)
        dc.drawArc(x + 11, y + 4, 6, Graphics.ARC_CLOCKWISE, 180, 0);
        dc.drawLine(x + 1, y + 5, x + 21, y + 5);
        dc.setPenWidth(1);
    }

    function drawDropletIcon(dc as Dc, x as Number, y as Number, col as Number) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y + 2, 5);
        dc.fillPolygon([[x, y - 7], [x - 5, y + 1], [x + 5, y + 1]]);
    }

    function drawTrendArrow(dc as Dc, x as Number, y as Number, trend as Number, upCol as Number, downCol as Number) as Void {
        if (trend > 0) {
            dc.setColor(upCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y - 7], [x - 6, y + 5], [x + 6, y + 5]]);
        } else if (trend < 0) {
            dc.setColor(downCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y + 7], [x - 6, y - 5], [x + 6, y - 5]]);
        }
    }

    function drawTideArrow(dc as Dc, x as Number, y as Number, rising as Boolean, upCol as Number, downCol as Number) as Void {
        if (rising) {
            dc.setColor(upCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y - 6], [x - 5, y + 4], [x + 5, y + 4]]);
        } else {
            dc.setColor(downCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y + 6], [x - 5, y - 4], [x + 5, y - 4]]);
        }
    }

    function drawBottomBatteryArc(
        dc as Dc,
        cx as Number,
        cy as Number,
        radius as Number,
        pct as Float,
        accentCol as Number,
        trackCol as Number,
        divCol as Number,
        isAOD as Boolean
    ) as Void {
        if (!isAOD) {
            dc.setColor(divCol, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(1);
            for (var i = 0; i < _battTicks.size(); i++) {
                var t = _battTicks[i];
                dc.drawLine(t[0], t[1], t[2], t[3]);
            }
        }

        var penW = isAOD ? 2 : 5;
        dc.setColor(trackCol, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(penW);
        dc.drawArc(cx, cy, radius, Graphics.ARC_COUNTER_CLOCKWISE, BATT_START_DEG, BATT_END_DEG);

        var clamped = pct < 0.0 ? 0.0 : (pct > 1.0 ? 1.0 : pct);
        var deltaDeg = Math.round(BATT_SWEEP_DEG * clamped).toNumber();
        var activeEnd = BATT_START_DEG + deltaDeg;
        if (clamped > 0.01 && activeEnd > BATT_START_DEG) {
            dc.setColor(accentCol, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(penW);
            dc.drawArc(cx, cy, radius, Graphics.ARC_COUNTER_CLOCKWISE, BATT_START_DEG, activeEnd);
        }
        dc.setPenWidth(1);
    }
}
