package campus.rdfz.forum;

// Recovered from classes.dex (androguard/DAD decompile, then cleaned up by hand).
// Behaviour, constants, channel name, method names, preference names and the
// Chinese error strings are EXACT; local variable names and formatting are not.

import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;

import androidx.annotation.NonNull;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MainActivity extends FlutterActivity {
    private static final int PICK = 51;

    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private MethodChannel.Result picker;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (Build.VERSION.SDK_INT >= 31) {
            // Drop the system splash immediately; Flutter draws the same mark.
            getSplashScreen().setOnExitAnimationListener(view -> view.remove());
        }
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), "campus.local")
                .setMethodCallHandler((call, result) -> {
                    switch (call.method) {
                        case "read":
                            result.success(getSharedPreferences("forum", MODE_PRIVATE)
                                    .getString("feed", "{}"));
                            break;
                        case "save":
                            getSharedPreferences("forum", MODE_PRIVATE).edit()
                                    .putString("feed", (String) call.arguments).apply();
                            result.success(null);
                            break;
                        case "photo":
                            if (picker != null) {
                                result.success(null);
                                return;
                            }
                            picker = result;
                            try {
                                startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT)
                                        .addCategory(Intent.CATEGORY_OPENABLE)
                                        .setType("image/*"), PICK);
                            } catch (RuntimeException e) {
                                picker = null;
                                result.error("picker", "未找到图片选择器", null);
                            }
                            // (Verified in the bytecode: this case jumps to the end, i.e. a
                            // real `break`; the decompiler output had dropped it.)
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
        if (requestCode != PICK) return;
        MethodChannel.Result r = picker;
        if (r == null) return;
        picker = null;
        if (resultCode == RESULT_OK && data != null && data.getData() != null) {
            Uri uri = data.getData();
            io.execute(() -> copyPhoto(uri, r));
        } else {
            r.success(null);
        }
    }

    /** Copies the picked image into app storage, max 12 MB (12582912 bytes). */
    private void copyPhoto(Uri uri, MethodChannel.Result r) {
        File out = null;
        try {
            if (!"content".equals(uri.getScheme())) throw new IOException();
            out = File.createTempFile("photo", ".img", getFilesDir());
            try (InputStream in = getContentResolver().openInputStream(uri);
                 OutputStream os = new FileOutputStream(out)) {
                if (in == null) throw new IOException();
                byte[] buf = new byte[16384];
                int total = 0;
                int n;
                while ((n = in.read(buf)) != -1) {
                    total += n;
                    if (total > 12582912) throw new IOException();
                    os.write(buf, 0, n);
                }
            }
            final String path = out.getAbsolutePath();
            runOnUiThread(() -> r.success(path));
        } catch (Exception e) {
            if (out != null) out.delete();
            runOnUiThread(() -> r.error("photo", "请选择小于 12 MB 的图片", null));
        }
    }

    @Override
    public void onDestroy() {
        io.shutdown();
        super.onDestroy();
    }
}
