import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

(:background)
class SwellHorizonApp extends Application.AppBase {

    private static const SYNC_INTERVAL_SEC = 3600;
    private static const MIN_RETRY_SEC     = 305;
    private static var _bgUpdated as Boolean = false;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state as Dictionary?) as Void {
    }

    function onStop(state as Dictionary?) as Void {
    }

    function getServiceDelegate() as [System.ServiceDelegate] {
        return [new MarineSyncService()];
    }

    function onBackgroundData(data as Application.PersistableType) as Void {
        _bgUpdated = true;
        registerHourlySync();
        WatchUi.requestUpdate();
    }

    (:typecheck(disableBackgroundCheck))
    function getInitialView() as [Views] or [Views, InputDelegates] {
        try {
            var hasLoc = Storage.getValue(MarineKeys.KEY_LAST_LOC) != null;
            var hasMarine = Storage.getValue(MarineKeys.KEY_MARINE_CACHE) != null;
            if (hasLoc && !hasMarine) {
                requestImmediateSync();
            } else {
                registerHourlySync();
            }
        } catch (ex) {
            registerHourlySync();
        }
        return [new SwellHorizonView()];
    }

    static function consumeBgUpdated() as Boolean {
        if (_bgUpdated) {
            _bgUpdated = false;
            return true;
        }
        return false;
    }

    static function registerHourlySync() as Void {
        try {
            if (Toybox has :Background) {
                Background.registerForTemporalEvent(new Time.Duration(SYNC_INTERVAL_SEC));
            }
        } catch (ex) {
        }
    }

    static function requestImmediateSync() as Void {
        try {
            if (!(Toybox has :Background)) {
                return;
            }
            var settings = System.getDeviceSettings();
            if (settings == null || !settings.phoneConnected) {
                return;
            }
            var lastTime = Background.getLastTemporalEventTime();
            if (lastTime == null) {
                Background.registerForTemporalEvent(Time.now());
            } else {
                var nextAllowed = lastTime.add(new Time.Duration(MIN_RETRY_SEC));
                var now = Time.now();
                if (nextAllowed.lessThan(now)) {
                    Background.registerForTemporalEvent(now);
                } else {
                    Background.registerForTemporalEvent(nextAllowed);
                }
            }
        } catch (ex) {
        }
    }
}
