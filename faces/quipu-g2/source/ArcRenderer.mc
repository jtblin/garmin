import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

module ArcRenderer {

    const COL_TICK = 0x1E2226;
    const SWEEP_DEG = 90.0;

    // Precomputed [x1, y1, x2, y2] tick segments (computed once in onLayout -> 0 trig calls/sec)
    var _topTicks as Array<Array<Number> > = [] as Array<Array<Number> >;
    var _botTicks as Array<Array<Number> > = [] as Array<Array<Number> >;
    var _initRadius as Number = -1;

    function init(cx as Number, cy as Number, radius as Number) as Void {
        if (_initRadius == radius && _topTicks.size() > 0) {
            return;
        }
        _initRadius = radius;
        _topTicks = computeTicks(cx, cy, radius, 135, 45, -5);
        _botTicks = computeTicks(cx, cy, radius, 225, 315, 5);
    }

    function computeTicks(
        cx as Number,
        cy as Number,
        radius as Number,
        startDeg as Number,
        endDeg as Number,
        stepDeg as Number
    ) as Array<Array<Number> > {
        var ticks = [] as Array<Array<Number> >;
        var rIn = radius - 4;
        var rOut = radius + 3;
        var deg = startDeg;
        while ((stepDeg < 0 && deg >= endDeg) || (stepDeg > 0 && deg <= endDeg)) {
            var rad = Math.toRadians(deg.toFloat());
            var cosV = Math.cos(rad);
            var sinV = Math.sin(rad);
            ticks.add([
                cx + Math.round(cosV * rIn).toNumber(),
                cy - Math.round(sinV * rIn).toNumber(),
                cx + Math.round(cosV * rOut).toNumber(),
                cy - Math.round(sinV * rOut).toNumber()
            ] as Array<Number>);
            deg += stepDeg;
        }
        return ticks;
    }

    function drawTopArc(
        dc as Dc,
        cx as Number,
        cy as Number,
        radius as Number,
        pct as Float,
        accentColor as Number,
        trackColor as Number,
        glowColor as Number
    ) as Void {
        drawArcBand(
            dc, cx, cy, radius, pct,
            135, 45, Graphics.ARC_CLOCKWISE, -1.0,
            _topTicks, accentColor, trackColor, glowColor
        );
    }

    function drawBottomArc(
        dc as Dc,
        cx as Number,
        cy as Number,
        radius as Number,
        pct as Float,
        accentColor as Number,
        trackColor as Number,
        glowColor as Number
    ) as Void {
        drawArcBand(
            dc, cx, cy, radius, pct,
            225, 315, Graphics.ARC_COUNTER_CLOCKWISE, 1.0,
            _botTicks, accentColor, trackColor, glowColor
        );
    }

    function drawArcBand(
        dc as Dc,
        cx as Number,
        cy as Number,
        radius as Number,
        pct as Float,
        startDeg as Number,
        endDeg as Number,
        direction as Graphics.ArcDirection,
        sweepSign as Float,
        ticks as Array<Array<Number> >,
        accentColor as Number,
        trackColor as Number,
        glowColor as Number
    ) as Void {
        // Precomputed static radial ticks
        dc.setColor(COL_TICK, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        for (var i = 0; i < ticks.size(); i++) {
            var t = ticks[i];
            dc.drawLine(t[0], t[1], t[2], t[3]);
        }

        // Background track
        dc.setColor(trackColor, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(4);
        dc.drawArc(cx, cy, radius, direction, startDeg, endDeg);

        // Active fill arc
        var clamped = pct < 0.0 ? 0.0 : (pct > 1.0 ? 1.0 : pct);
        var deltaDeg = Math.round(SWEEP_DEG * clamped).toNumber();
        var activeEnd = startDeg + (sweepSign < 0.0 ? -deltaDeg : deltaDeg);
        if (clamped > 0.01 && activeEnd != startDeg) {
            dc.setColor(accentColor, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(5);
            dc.drawArc(cx, cy, radius, direction, startDeg, activeEnd);
        }

        // Glowing marker dot at tip
        var tipDeg = startDeg.toFloat() + (sweepSign * SWEEP_DEG * clamped);
        drawMarkerDot(dc, cx, cy, radius, tipDeg, glowColor);

        // Restore clean pen state
        dc.setPenWidth(1);
    }

    function drawMarkerDot(
        dc as Dc,
        cx as Number,
        cy as Number,
        radius as Number,
        deg as Float,
        glowColor as Number
    ) as Void {
        var rad = Math.toRadians(deg);
        var mx = cx + Math.round(Math.cos(rad) * radius).toNumber();
        var my = cy - Math.round(Math.sin(rad) * radius).toNumber();
        dc.setColor(glowColor, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(mx, my, 6);
        dc.setColor(0xFFFFFF, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(mx, my, 3);
    }
}
