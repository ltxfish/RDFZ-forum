package campus.rdfz.forum;

// Recovered from classes.dex (androguard/DAD decompile, then cleaned up by hand).
// The local storage channel remains backwards compatible; 0.3.3 adds bounded
// private-video imports and uses the same durable media cleanup contract.

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.PowerManager;
import android.view.Surface;
import android.view.SurfaceHolder;
import android.os.Build;
import android.os.Bundle;

import androidx.annotation.NonNull;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.android.FlutterSurfaceView;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.HashSet;
import java.util.HashMap;
import java.util.Map;
import java.util.List;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MainActivity extends FlutterActivity {
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private ForumAttachmentImporter attachmentImporter;
    private ForumMediaPlayback playback;
    private LocalVideoPlayer localVideo;
    private ForumUsageHealth usageHealth;
    private android.view.View pendingSystemSplash;
    private boolean flutterFramePresented;

    // The Activity theme remains black under the system's launch drawable.
    // Release the overlay once Flutter has actually presented a frame, not
    // when a Java timer expires, even when stored preferences/load are slow.
    @Override
    public void onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed();
        flutterFramePresented = true;
        if (pendingSystemSplash != null) {
            if (Build.VERSION.SDK_INT >= 31) {
                ((android.window.SplashScreenView) pendingSystemSplash).remove();
            }
            pendingSystemSplash = null;
        }
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (Build.VERSION.SDK_INT >= 31) {
            getSplashScreen().setOnExitAnimationListener(view -> {
                if (flutterFramePresented) {
                    view.remove();
                } else {
                    pendingSystemSplash = view;
                }
            });
        }
    }

    // Flutter renders into a separate surface. A ViewGroup's Android 15
    // request does not propagate to its children. Never touch video surfaces.
    private SurfaceHolder flutterHolder;
    private float surfaceRate = Float.NaN;

    private final SurfaceHolder.Callback rateCallback = new SurfaceHolder.Callback() {
        @Override public void surfaceCreated(SurfaceHolder holder) {
            surfaceRate = Float.NaN;
            preferSmoothDisplay();
        }

        @Override public void surfaceChanged(SurfaceHolder holder, int format, int w, int h) {
            preferSmoothDisplay();
        }

        @Override public void surfaceDestroyed(SurfaceHolder holder) {
            surfaceRate = Float.NaN;
        }
    };

    @Override
    public void onFlutterSurfaceViewCreated(@NonNull FlutterSurfaceView view) {
        super.onFlutterSurfaceViewCreated(view);
        if (Build.VERSION.SDK_INT < 30) return;
        if (flutterHolder != null) flutterHolder.removeCallback(rateCallback);
        flutterHolder = view.getHolder();
        flutterHolder.addCallback(rateCallback);
    }

    private final BroadcastReceiver powerMode = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) {
            preferSmoothDisplay();
        }
    };

    @Override
    protected void onStart() {
        super.onStart();
        // This filter contains only the system's protected power broadcast.
        registerReceiver(powerMode, new IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED));
    }

    @Override
    protected void onStop() {
        unregisterReceiver(powerMode);
        super.onStop();
    }

    @Override
    protected void onResume() {
        super.onResume();
        preferSmoothDisplay();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        // Re-check the active display after a chooser or a system overlay.
        if (hasFocus) preferSmoothDisplay();
    }

    // Display preferences only. Never switch resolution or write system
    // settings. The system can lower the rate for power or thermal limits.
    @SuppressWarnings("deprecation")
    private void preferSmoothDisplay() {
        try {
            android.view.Display screen = getWindowManager().getDefaultDisplay();
            android.os.PowerManager power = (android.os.PowerManager) getSystemService(POWER_SERVICE);
            float requested = 0f;
            if (screen != null && power != null && !power.isPowerSaveMode()) {
                android.view.Display.Mode current = screen.getMode();
                for (android.view.Display.Mode candidate : screen.getSupportedModes()) {
                    if (candidate.getPhysicalWidth() == current.getPhysicalWidth()
                            && candidate.getPhysicalHeight() == current.getPhysicalHeight()
                            && candidate.getRefreshRate() > 61f) {
                        requested = Math.max(requested, candidate.getRefreshRate());
                    }
                }
            }
            android.view.WindowManager.LayoutParams attrs = getWindow().getAttributes();
            if (attrs.preferredRefreshRate != requested) {
                attrs.preferredRefreshRate = requested;
                getWindow().setAttributes(attrs);
            }
            if (Build.VERSION.SDK_INT >= 30 && flutterHolder != null && surfaceRate != requested) {
                Surface surface = flutterHolder.getSurface();
                if (surface.isValid()) {
                    // DEFAULT for interactive UI, never FIXED_SOURCE. Zero clears
                    // our preference when battery saver becomes active.
                    surface.setFrameRate(requested, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT);
                    surfaceRate = requested;
                }
            }
            // Android 15+ can consider a view's rate vote on adaptive panels.
            // Keep the OS default on power saver and on 60 Hz-only displays.
            if (Build.VERSION.SDK_INT >= 35) {
                android.view.View content = findViewById(FLUTTER_VIEW_ID);
                if (content != null && content.getRequestedFrameRate() != requested) {
                    content.setRequestedFrameRate(requested);
                }
            }
        } catch (RuntimeException ignored) {
            // A hot-unplugged display or a vendor restriction keeps OS defaults.
        }
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        playback=new ForumMediaPlayback(this,flutterEngine.getDartExecutor().getBinaryMessenger(),io);
        attachmentImporter = new ForumAttachmentImporter(this, flutterEngine.getDartExecutor().getBinaryMessenger(), playback);
        localVideo = new LocalVideoPlayer(flutterEngine.getDartExecutor().getBinaryMessenger(), flutterEngine.getRenderer(), playback, attachmentImporter);
        DirectMessageStorage.register(this, flutterEngine.getDartExecutor().getBinaryMessenger(), io);
        usageHealth = new ForumUsageHealth(this, flutterEngine.getDartExecutor().getBinaryMessenger(), io);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), "campus.local")
                .setMethodCallHandler((call, result) -> {
                    switch (call.method) {
                        case "packageName":
                            result.success(getPackageName());
                            break;
                        case "read":
                            result.success(getSharedPreferences("forum", MODE_PRIVATE)
                                    .getString("feed", "{}"));
                            break;
                        case "pickBackdrop":
                            attachmentImporter.pick("backdrop", null, false, result);
                            break;
                        case "readAppearance": {
                            // Independent local UI preferences; never touch the
                            // existing forum/feed record or user media.
                            android.content.SharedPreferences prefs =
                                    getSharedPreferences("appearance", MODE_PRIVATE);
                            Map<String, ?> saved = prefs.getAll();
                            Map<String, Object> appearance = new HashMap<>();
                            Object dark = saved.get("dark");
                            Object done = saved.get("welcomeDone");
                            appearance.put("dark", dark instanceof Boolean ? dark : true);
                            appearance.put("welcomeDone", done instanceof Boolean ? done : false);
                            // Older records have only the two booleans. Omit
                            // unknown values; Dart falls back to those defaults.
                            for (String key : new String[]{"mode", "accent", "readingSize", "dock", "motion"}) {
                                Object value = saved.get(key);
                                if (value instanceof String) appearance.put(key, value);
                            }
                            Object backdrop = saved.get("backdrop");
                            Object strength = saved.get("backdropStrength");
                            File photo = ownedBackdrop(saved.get("backdropPath"));
                            if (backdrop instanceof String) appearance.put("backdrop", backdrop);
                            if (strength instanceof Integer) appearance.put("backdropStrength", strength);
                            if (photo != null) appearance.put("backdropPath", photo.getAbsolutePath());
                            Object customAccent = saved.get("customAccent");
                            if (customAccent instanceof Long) appearance.put("customAccent", customAccent);
                            Object active = saved.get("localExperienceActive");
                            if (active instanceof Boolean) appearance.put("localExperienceActive", active);
                            result.success(appearance);
                            break;
                        }
                        case "writeAppearance": {
                            if (!(call.arguments instanceof Map)) {
                                result.error("appearance", "外观设置格式错误", null);
                                break;
                            }
                            Map<?, ?> appearance = (Map<?, ?>) call.arguments;
                            Object dark = appearance.get("dark");
                            Object done = appearance.get("welcomeDone");
                            if (!(dark instanceof Boolean) || !(done instanceof Boolean)) {
                                result.error("appearance", "外观设置格式错误", null);
                                break;
                            }
                            final boolean darkValue = (Boolean) dark;
                            final boolean doneValue = (Boolean) done;
                            final Object mode = appearance.containsKey("mode") ? appearance.get("mode")
                                    : (darkValue ? "dark" : "light");
                            final Object accent = appearance.containsKey("accent") ? appearance.get("accent") : "blue";
                            final Object reading = appearance.containsKey("readingSize") ? appearance.get("readingSize") : "standard";
                            if (!("system".equals(mode) || "light".equals(mode) || "dark".equals(mode))
                                    || !("blue".equals(accent) || "teal".equals(accent) || "indigo".equals(accent) || "slate".equals(accent))
                                    || !("standard".equals(reading) || "large".equals(reading) || "extraLarge".equals(reading))) {
                                result.error("appearance", "外观设置格式错误", null);
                                break;
                            }
                            final Object dock = appearance.get("dock"), motion = appearance.get("motion");
                            if ((dock != null && !("halo".equals(dock) || "line".equals(dock) || "capsule".equals(dock)))
                                    || (motion != null && !("vivid".equals(motion) || "quick".equals(motion) || "off".equals(motion)))) {
                                result.error("appearance", "外观设置格式错误", null);
                                break;
                            }
                            final Object backdrop = appearance.get("backdrop");
                            final Object strength = appearance.get("backdropStrength");
                            final Object path = appearance.get("backdropPath");
                            if ((backdrop != null && !("plain".equals(backdrop) || "campus".equals(backdrop)
                                    || "photo".equals(backdrop) || "mist".equals(backdrop)))
                                    || (strength != null && (!(strength instanceof Integer)
                                    || (Integer)strength < 0 || (Integer)strength > 100))
                                    || (path != null && !(path instanceof String))
                                    || (path == null && "photo".equals(backdrop))) {
                                result.error("appearance", "背景设置无效", null);
                                break;
                            }
                            final Object customColor = appearance.get("customAccent");
                            final Object active = appearance.get("localExperienceActive");
                            if ((customColor != null && (!(customColor instanceof Integer || customColor instanceof Long)
                                    || ((Number) customColor).longValue() < 0xFF000000L
                                    || ((Number) customColor).longValue() > 0xFFFFFFFFL))
                                    || (active != null && !(active instanceof Boolean))) {
                                result.error("appearance", "外观设置格式错误", null);
                                break;
                            }
                            io.execute(() -> {
                                try {
                                    android.content.SharedPreferences prefs = getSharedPreferences("appearance", MODE_PRIVATE);
                                    File oldPhoto = ownedBackdrop(prefs.getString("backdropPath", null));
                                    File newPhoto = ownedBackdrop(path);
                                    if (path != null && newPhoto == null) throw new IOException("backdrop missing");
                                    android.content.SharedPreferences.Editor editor = prefs.edit();
                                    editor.putString("backdrop", (String)backdrop);
                                    editor.putString("backdropPath", (String)path);
                                    if (strength == null) editor.remove("backdropStrength");
                                    else editor.putInt("backdropStrength", (Integer)strength);
                                    editor.putString("dock", (String) dock);
                                    editor.putString("motion", (String) motion);
                                    if (customColor == null) editor.remove("customAccent");
                                    else editor.putLong("customAccent", ((Number) customColor).longValue());
                                    if (active == null || Boolean.TRUE.equals(active)) editor.remove("localExperienceActive");
                                    else editor.putBoolean("localExperienceActive", false);
                                    if (!editor
                                            .putBoolean("dark", darkValue)
                                            .putBoolean("welcomeDone", doneValue)
                                            .putString("mode", (String) mode)
                                            .putString("accent", (String) accent)
                                            .putString("readingSize", (String) reading).commit())
                                        throw new IOException("appearance commit failed");
                                    if (oldPhoto != null && !oldPhoto.equals(newPhoto)) oldPhoto.delete();
                                    runOnUiThread(() -> result.success(null));
                                } catch (Exception e) {
                                    runOnUiThread(() -> result.error("appearance", "外观设置保存失败", null));
                                }
                            });
                            break;
                        }
                        case "save":
                            final String raw = (String) call.arguments;
                            io.execute(() -> {
                                try {
                                    if (!getSharedPreferences("forum", MODE_PRIVATE).edit().putString("feed", raw).commit())
                                        throw new IOException("commit failed");
                                    runOnUiThread(() -> result.success(null));
                                } catch (Exception e) {
                                    runOnUiThread(() -> result.error("save", "本机数据保存失败", null));
                                }
                            });
                            break;
                        case "discardPhoto":
                            final String path = (String) call.arguments;
                            io.execute(() -> {
                                try {
                                    File file = ownedMedia(path);
                                    if (file != null && file.isFile() && !file.delete()) throw new IOException("delete failed");
                                    runOnUiThread(() -> result.success(null));
                                } catch (Exception e) {
                                    runOnUiThread(() -> result.error("media-cleanup", "媒体清理失败", null));
                                }
                            });
                            break;
                        case "prunePhotos":
                            final List<?> keep = (List<?>) call.arguments;
                            io.execute(() -> {
                                try { prunePhotos(keep); runOnUiThread(() -> result.success(null)); }
                                catch (Exception e) {
                                    runOnUiThread(() -> result.error("media-cleanup", "媒体清理失败", null));
                                }
                            });
                            break;
                        case "photo":
                        case "video":
                        case "file":
                            attachmentImporter.pick(call.method, call.arguments, false, result);
                            break;
                        case "privateAttachment": {
                            Object kind = call.argument("kind");
                            attachmentImporter.pick(kind instanceof String ? (String) kind : null, call.arguments, true, result);
                            break;
                        }
                        case "exportAttachment":
                            attachmentImporter.export(call.arguments, result);
                            break;
                        case "cancelAttachmentImport":
                            attachmentImporter.cancel(call.arguments, result);
                            break;
                        case "privateAttachmentPath":
                        case "discardPrivateAttachment":
                        case "prunePrivateAttachments":
                            attachmentImporter.privateOperation(call.method, call.arguments, result);
                            break;
                        case "share":
                            startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND)
                                    .setType("text/plain")
                                    .putExtra(Intent.EXTRA_TEXT, (String) call.arguments), "分享帖子"));
                            result.success(null);
                            break;
                        default:
                            result.notImplemented();
                    }
                });
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (attachmentImporter != null) attachmentImporter.onActivityResult(requestCode, resultCode, data);
    }

    // Only app-created media files, including the old direct filesDir photo
    // layout. Video files were never stored there; require the private media
    // directory and reject symlink/canonical-path escapes for both formats.
    private File ownedBackdrop(Object value) {
        if (!(value instanceof String)) return null;
        File file = new File((String)value);
        if (!file.getName().matches("photo[-0-9]+[.]jpg")) return null;
        try {
            File dir = new File(getFilesDir().getCanonicalFile(), "forum_backdrops");
            if (!dir.equals(file.getParentFile()) || !file.equals(file.getCanonicalFile())
                    || !file.isFile()) return null;
            return file;
        } catch (IOException e) {
            return null;
        }
    }

    private File ownedMedia(String path) throws IOException {
        if (path == null) return null;
        File file = new File(path);
        File parent = file.getParentFile();
        String name = file.getName();
        boolean photo = name.matches("photo[-0-9]+\\.(img|jpg|jpeg|png|gif|webp)");
        boolean video = name.matches("video[-0-9]+\\.(mp4|mov|webm|3gp|mkv)");
        boolean document = name.matches("file[-0-9]+\\.bin");
        if (parent == null || (!photo && !video && !document)) return null;
        File root = getFilesDir().getCanonicalFile();
        File media = new File(root, "forum_media");
        if (!media.equals(media.getCanonicalFile())) return null;
        File canonicalParent = parent.getCanonicalFile();
        if (photo && canonicalParent.equals(root) && !name.endsWith(".img")) return null;
        if ((video || document) ? !media.equals(canonicalParent)
                  : (!root.equals(canonicalParent) && !media.equals(canonicalParent))) return null;
        File canonical = file.getCanonicalFile();
        return canonical.equals(new File(canonicalParent, name)) ? canonical : null;
    }
    private void prunePhotos(List<?> paths) throws IOException {
        Set<String> keep = new HashSet<>();
        if (paths != null) for (Object path : paths) if (path instanceof String) {
            File file = ownedMedia((String) path);
            if (file != null) keep.add(file.getAbsolutePath());
        }
        File root = getFilesDir().getCanonicalFile();
        File media = new File(root, "forum_media");
        if (!media.equals(media.getCanonicalFile())) throw new IOException("unsafe media directory");
        for (File dir : new File[]{root, media}) {
            if (!dir.exists()) continue;
            File[] files = dir.listFiles();
            if (files == null) throw new IOException("list failed");
            for (File candidate : files) {
                if (dir.equals(media) && candidate.isFile()
                        && (attachmentImporter == null || !attachmentImporter.hasActiveCopy())
                        && candidate.getName().matches("(import|convert)[-0-9]+\\.part")
                        && candidate.equals(candidate.getCanonicalFile())
                        && System.currentTimeMillis() - candidate.lastModified() > 3600000L) {
                    if (!candidate.delete()) throw new IOException("stale import cleanup failed");
                    continue;
                }
                File file = ownedMedia(candidate.getAbsolutePath());
                if (file != null && file.isFile() && !keep.contains(file.getAbsolutePath()) && !file.delete())
                    throw new IOException("delete failed");
            }
        }
    }

    @Override
    public void onDestroy() {
        if (flutterHolder != null) flutterHolder.removeCallback(rateCallback);
        if(attachmentImporter!=null)attachmentImporter.close();
        if (localVideo != null) localVideo.close();
        if(playback!=null)playback.close();
        if (usageHealth != null) usageHealth.dispose();
        io.shutdown();
        super.onDestroy();
    }
}
