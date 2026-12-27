package campus.rdfz.forum;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.io.IOException;
import java.util.concurrent.Executor;
import org.json.JSONObject;

/** Opt-in, aggregate local foreground-use reminder. No identity/network data. */
final class ForumUsageHealth {
    private static final String PREFS = "campus_usage_health";
    private static final String RECORD = "today";
    private final MethodChannel channel;

    ForumUsageHealth(Activity activity, BinaryMessenger messenger, Executor io) {
        final Context app = activity.getApplicationContext();
        channel = new MethodChannel(messenger, "campus.usage.health");
        channel.setMethodCallHandler((call, result) -> {
            if ("read".equals(call.method)) {
                io.execute(() -> {
                    try {
                        String record = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                                .getString(RECORD, null);
                        activity.runOnUiThread(() -> result.success(record));
                    } catch (Exception e) {
                        activity.runOnUiThread(() -> result.error("usage_read_failed", "本机使用记录读取失败", null));
                    }
                });
            } else if ("write".equals(call.method)) {
                final Object raw = call.arguments;
                if (!(raw instanceof String) || ((String) raw).length() > 512) {
                    result.error("usage_bad_record", "本机使用记录格式错误", null);
                    return;
                }
                final String value = (String) raw;
                final boolean erase;
                try {
                    JSONObject record = new JSONObject(value);
                    Object schema = record.get("schema");
                    Object day = record.get("day");
                    Object elapsed = record.get("foregroundMs");
                    Object budget = record.get("budgetMinutes");
                    Object notified = record.get("notified");
                    if (record.length() != 5 || !(schema instanceof Integer)
                            || (Integer) schema != 1 || !(day instanceof String)
                            || !(elapsed instanceof Integer) || !(budget instanceof Integer)
                            || !(notified instanceof Boolean)) throw new IOException("invalid record");
                    int ms = (Integer) elapsed;
                    int minutes = (Integer) budget;
                    erase = minutes == 0;
                    if (ms < 0 || ms > 172800000 ||
                            !(minutes == 0 || minutes == 30 || minutes == 60 || minutes == 90 || minutes == 120) ||
                            (erase && (ms != 0 || !((String) day).isEmpty() || (Boolean) notified)) ||
                            (!erase && !((String) day).matches("\\d{4}-\\d{2}-\\d{2}")))
                        throw new IOException("invalid values");
                } catch (Exception e) {
                    result.error("usage_bad_record", "本机使用记录格式错误", null);
                    return;
                }
                io.execute(() -> {
                    try {
                        SharedPreferences.Editor editor = app.getSharedPreferences(PREFS,
                                Context.MODE_PRIVATE).edit();
                        if (erase) editor.remove(RECORD); else editor.putString(RECORD, value);
                        if (!editor.commit()) throw new IOException("commit returned false");
                        activity.runOnUiThread(() -> result.success(null));
                    } catch (Exception e) {
                        activity.runOnUiThread(() -> result.error("usage_save_failed", "本机使用记录保存失败", null));
                    }
                });
            } else {
                result.notImplemented();
            }
        });
    }

    void dispose() {
        channel.setMethodCallHandler(null);
    }
}
