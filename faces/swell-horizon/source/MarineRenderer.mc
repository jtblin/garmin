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
        glowCol as Number,
        trackCol as Number,
        divCol as Number,
        labelCol as Number,
        rangeText as String,
        fTiny as FontResource or Graphics.FontDefinition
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

        // Height differential bracket & label on right (e.g. "1.6m")
        if (rangeText.length() > 0) {
            var bx = xRight + 8;
            var yTop = yMid - amp;
            var yLow = yMid + amp;
            dc.setColor(divCol, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(bx - 3, yTop, bx, yTop);
            dc.drawLine(bx, yTop, bx, yLow);
            dc.drawLine(bx - 3, yLow, bx, yLow);
            dc.setColor(labelCol, Graphics.COLOR_TRANSPARENT);
            dc.drawText(xRight + 14, yMid, fTiny, rangeText, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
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

        var trackPoly = buildSmoothRibbon(xs, ys, 1.4f);
        if (trackPoly.size() >= 4) {
            dc.setColor(trackCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon(trackPoly);
            dc.fillCircle(Math.round(xs[0]).toNumber(), Math.round(ys[0]).toNumber(), 1);
            dc.fillCircle(Math.round(xs[count - 1]).toNumber(), Math.round(ys[count - 1]).toNumber(), 1);
        }

        // Active past-to-now ribbon terminating smoothly at (curX, curY)
        var clampedF = curFrac < 0.0 ? 0.0 : (curFrac > 1.0 ? 1.0 : curFrac);
        var curX = xLeftF + clampedF * w;
        var curY = yBot - curYNorm * hSpan;

        var actX = [] as Array<Float>;
        var actY = [] as Array<Float>;
        for (var i = 0; i < count; i++) {
            var u = i.toFloat() / (count - 1).toFloat();
            if (u < clampedF - 0.005f) {
                actX.add(xs[i]);
                actY.add(ys[i]);
            }
        }
        actX.add(curX);
        actY.add(curY);

        if (actX.size() >= 2) {
            var activePoly = buildSmoothRibbon(actX, actY, 1.6f);
            if (activePoly.size() >= 4) {
                dc.setColor(accentCol, Graphics.COLOR_TRANSPARENT);
                dc.fillPolygon(activePoly);
                dc.fillCircle(Math.round(actX[0]).toNumber(), Math.round(actY[0]).toNumber(), 1);
            }
        }

        // Current tide position dot
        var dotX = Math.round(curX).toNumber();
        var dotY = Math.round(curY).toNumber();
        dc.setColor(glowCol, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(dotX, dotY, 6);
        dc.setColor(accentCol, Graphics.COLOR_TRANSPARENT);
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
        // Two crisp stacked wave crests (18x12 centered at y)
        for (var row = 0; row < 2; row++) {
            var baseY = y - 3 + row * 6;
            dc.drawLine(x, baseY + 2, x + 4, baseY - 2);
            dc.drawLine(x + 4, baseY - 2, x + 9, baseY + 2);
            dc.drawLine(x + 9, baseY + 2, x + 13, baseY - 2);
            dc.drawLine(x + 13, baseY - 2, x + 17, baseY + 2);
        }
        dc.setPenWidth(1);
    }

    function drawWindIcon(dc as Dc, x as Number, y as Number, col as Number) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(x, y - 4, x + 13, y - 4);
        dc.drawArc(x + 13, y - 6, 2, Graphics.ARC_COUNTER_CLOCKWISE, 270, 90);
        dc.drawLine(x, y, x + 17, y);
        dc.drawLine(x + 3, y + 4, x + 12, y + 4);
        dc.drawArc(x + 12, y + 6, 2, Graphics.ARC_CLOCKWISE, 90, 270);
        dc.setPenWidth(1);
    }

    function drawBaroIcon(dc as Dc, x as Number, y as Number, col as Number, needleCol as Number) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawArc(x + 9, y + 4, 8, Graphics.ARC_CLOCKWISE, 180, 0);
        dc.setColor(needleCol, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(x + 9, y + 4, x + 14, y - 2);
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + 9, y + 4, 2);
        dc.setPenWidth(1);
    }

    function drawSunIcon(dc as Dc, x as Number, y as Number, col as Number, isRising as Boolean) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        // Up/down chevron
        if (isRising) {
            dc.drawLine(x + 6, y - 4, x + 9, y - 7);
            dc.drawLine(x + 9, y - 7, x + 12, y - 4);
        } else {
            dc.drawLine(x + 6, y - 7, x + 9, y - 4);
            dc.drawLine(x + 9, y - 4, x + 12, y - 7);
        }
        // Half sun + horizon
        dc.drawArc(x + 9, y + 3, 5, Graphics.ARC_CLOCKWISE, 180, 0);
        dc.drawLine(x + 1, y + 4, x + 17, y + 4);
        dc.setPenWidth(1);
    }

    function drawDropletIcon(dc as Dc, x as Number, y as Number, col as Number) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y + 2, 4);
        dc.fillPolygon([[x, y - 6], [x - 4, y + 1], [x + 4, y + 1]]);
    }

    function drawTrendArrow(dc as Dc, x as Number, y as Number, trend as Number, upCol as Number, downCol as Number) as Void {
        if (trend > 0) {
            dc.setColor(upCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y - 6], [x - 5, y + 4], [x + 5, y + 4]]);
        } else if (trend < 0) {
            dc.setColor(downCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y + 6], [x - 5, y - 4], [x + 5, y - 4]]);
        }
    }

    function drawTideArrow(dc as Dc, x as Number, y as Number, rising as Boolean, upCol as Number, downCol as Number) as Void {
        if (rising) {
            dc.setColor(upCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y - 5], [x - 4, y + 3], [x + 4, y + 3]]);
        } else {
            dc.setColor(downCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, y + 5], [x - 4, y - 3], [x + 4, y - 3]]);
        }
    }

    function drawCompassRose(
        dc as Dc,
        cx as Number,
        cy as Number,
        r as Number,
        windDeg as Number,
        swellDeg as Number,
        windCol as Number,
        swellCol as Number,
        divCol as Number,
        labelCol as Number,
        whiteCol as Number,
        bgCol as Number,
        fTiny as FontResource or Graphics.FontDefinition
    ) as Void {
        // Dark compass backing & border ring
        dc.setColor(0x090C10, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, r);
        dc.setColor(divCol, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawCircle(cx, cy, r);

        // E, S, W tick marks
        dc.setColor(labelCol, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(cx + r - 4, cy, cx + r, cy);
        dc.drawLine(cx, cy + r - 4, cx, cy + r);
        dc.drawLine(cx - r, cy, cx - r + 4, cy);

        // North marker with clean background notch
        dc.setColor(bgCol, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(cx - 6, cy - r - 4, 12, 9);
        dc.setColor(whiteCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, cy - r, fTiny, "N", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Wind direction needle
        if (windDeg >= 0) {
            var wRad = Math.toRadians((windDeg - 90).toFloat());
            var bRad = Math.toRadians((windDeg + 90).toFloat());
            var lRad = Math.toRadians((windDeg - 180).toFloat());
            var rRad = Math.toRadians(windDeg.toFloat());

            var tipX = cx + Math.round(Math.cos(wRad) * (r - 6).toFloat()).toNumber();
            var tipY = cy + Math.round(Math.sin(wRad) * (r - 6).toFloat()).toNumber();
            var tailX = cx + Math.round(Math.cos(bRad) * (r - 11).toFloat()).toNumber();
            var tailY = cy + Math.round(Math.sin(bRad) * (r - 11).toFloat()).toNumber();
            var leftX = cx + Math.round(Math.cos(lRad) * 4.0f).toNumber();
            var leftY = cy + Math.round(Math.sin(lRad) * 4.0f).toNumber();
            var rightX = cx + Math.round(Math.cos(rRad) * 4.0f).toNumber();
            var rightY = cy + Math.round(Math.sin(rRad) * 4.0f).toNumber();

            dc.setColor(windCol, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[tipX, tipY], [leftX, leftY], [tailX, tailY], [rightX, rightY]]);
            dc.setColor(whiteCol, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx, cy, 2);
        }

        // Swell direction dot on perimeter
        if (swellDeg >= 0) {
            var sRad = Math.toRadians((swellDeg - 90).toFloat());
            var sx = cx + Math.round(Math.cos(sRad) * (r - 1).toFloat()).toNumber();
            var sy = cy + Math.round(Math.sin(sRad) * (r - 1).toFloat()).toNumber();
            dc.setColor(bgCol, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(sx, sy, 4);
            dc.setColor(swellCol, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(sx, sy, 3);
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
