package campus.rdfz.forum;

import android.app.Activity;
import android.content.ClipData;
import android.content.ContentResolver;
import android.content.Intent;
import android.content.res.AssetFileDescriptor;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.ImageDecoder;
import android.media.MediaMetadataRetriever;
import android.net.Uri;
import android.os.Build;
import android.os.CancellationSignal;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.OpenableColumns;
import android.provider.DocumentsContract;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.*;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;

/** Explicit SAF-selected input only. Stream to staged private storage, then publish
 * a complete, fsynced file. Copying never occupies the feed/identity save executor. */
final class ForumAttachmentImporter {
    static final int REQUEST = 51;
    static final int EXPORT_REQUEST = 53;
    static final long PHOTO_LIMIT = 40L * 1024 * 1024;
    static final long VIDEO_LIMIT = 128L * 1024 * 1024;
    static final long FILE_LIMIT = 128L * 1024 * 1024;
    private final Activity activity;
    private final MethodChannel progress;
    private final ForumMediaPlayback playback;
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final ExecutorService interrupter = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private volatile Request active;
    private volatile boolean closed;

    private static final class ImportFailure extends IOException {
        final String message;
        ImportFailure(String message) { this.message = message; }
    }
    private static final class Request {
        final String id, kind, account;
        final MethodChannel.Result result;
        final CancellationSignal signal = new CancellationSignal();
        volatile InputStream stream;
        volatile OutputStream sink;
        volatile boolean cancelled;
        boolean copying, exporting, backdrop;
        File exportSource;
        long lastNotice;
        Request(String id, String kind, String account, MethodChannel.Result result) {
            this.id=id; this.kind=kind; this.account=account; this.result=result;
        }
    }
    private static final class Info {
        String name, mime;
        long size = -1;
    }
    ForumAttachmentImporter(Activity activity, BinaryMessenger messenger,
                            ForumMediaPlayback playback) {
        this.activity=activity; this.playback=playback;
        progress = new MethodChannel(messenger, "campus.attachments.progress");
    }
    static boolean validAccount(String account) {
        return account != null && account.matches("[A-Za-z0-9][A-Za-z0-9_.:-]{0,79}")
                && !account.matches("[0-9]+");
    }
    private static String string(Map<?,?> args, String key) {
        Object x=args==null?null:args.get(key); return x instanceof String?(String)x:null;
    }
    void pick(String kind, Object raw, boolean privateScope, MethodChannel.Result result) {
        if (closed || active!=null) {
            result.error("picker_busy", "已有附件正在选择或读取，请稍后重试", null); return;
        }
        boolean backdrop = !privateScope && "backdrop".equals(kind);
        if (backdrop) kind = "photo";
        Map<?,?> args=raw instanceof Map?(Map<?,?>)raw:null;
        String account=privateScope?string(args,"account"):null;
        if (privateScope && !validAccount(account)) {
            result.error("invalid_owner", "当前私聊账号不可用", null); return;
        }
        if (!("photo".equals(kind)||"video".equals(kind)||"file".equals(kind))) {
            result.error("invalid_kind", "不支持的附件类型", null); return;
        }
        String id=string(args,"requestId");
        if (id!=null && !id.matches("[A-Za-z0-9_-]{1,80}")) {
            result.error("invalid_request", "附件请求无效",null);return;
        }
        Request r=new Request(id,kind,account,result);
        r.backdrop = backdrop;
        active=r;
        Intent intent=new Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            .setType("photo".equals(kind)?"image/*":"video".equals(kind)?"video/*":"*/*");
        // Existing UI supports repeated additions. Single request = single path.
        intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE,false);
        try {
            activity.startActivityForResult(intent,REQUEST);
        } catch (RuntimeException ex) {
            // Some OEMs have a GET_CONTENT picker but no document activity.
            try {
                intent.setAction(Intent.ACTION_GET_CONTENT);
                activity.startActivityForResult(intent,REQUEST);
            } catch(RuntimeException fallback) {
                active=null;result.error("picker","未找到系统文件选择器",null);
            }
        }
    }
    /** Explicitly selected destination via SAF. No FileProvider exposing the
     * private account directory and no automatic launch of untrusted content. */
    void export(Object raw,MethodChannel.Result result){
        if(closed||active!=null){result.error("picker_busy","已有附件操作正在进行",null);return;}
        Map<?,?> args=raw instanceof Map?(Map<?,?>)raw:null;
        String id=string(args,"requestId"),account=string(args,"account");
        String source=string(args,"path"), privateId=string(args,"id");
        String name=sanitizeName(string(args,"name")),mime=cleanMime(string(args,"mime"));
        if(id==null||!id.matches("[A-Za-z0-9_-]{1,80}")||
            (account!=null&&!validAccount(account))){
            result.error("invalid_export","文件请求无效",null);return;
        }
        Request r=new Request(id,"file",account,result);r.exporting=true;active=r;
        worker.execute(()->{
            try {
                File f;
                if(account!=null){
                    if(privateId==null||!privateId.endsWith(".bin"))throw new IOException("kind");
                    f=privateFile(account,privateId);
                }else{
                    if(source==null)throw new IOException("source");
                    File rawFile=new File(source);
                    if(!rawFile.getName().matches("file[-0-9]+\\.bin"))throw new IOException("kind");
                    f=new File(publicDirectory(),rawFile.getName());
                    if(!f.equals(rawFile.getCanonicalFile())||!f.equals(f.getCanonicalFile()))throw new IOException("path");
                }
                if(!f.isFile()||f.length()<=0||f.length()>FILE_LIMIT)throw new IOException("missing");
                r.exportSource=f;
                main.post(()->{
                    if(active!=r||closed)return;
                    if(r.cancelled){active=null;result.success(null);return;}
                    try {
                        activity.startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                            .setType(mime).putExtra(Intent.EXTRA_TITLE,name),EXPORT_REQUEST);
                    }catch(RuntimeException e){active=null;result.error("export_picker","系统无法选择保存位置",null);}
                });
            }catch(Exception e){main.post(()->{if(active==r&&!closed){active=null;result.error("export_source","本机文件不可用，无法另存",null);}});}
        });
    }
    private void exportCopy(Request r,Uri destination){
        long size=r.exportSource.length();
        try {
            if(r.cancelled)throw new AttachmentCopy.CancelledException();
            if(size<=0||size>FILE_LIMIT)throw new IOException("source");
            notice(r,"copying",0,size,true);
            try(AssetFileDescriptor afd=activity.getContentResolver().openAssetFileDescriptor(destination,"w",r.signal);
                 InputStream in=new FileInputStream(r.exportSource)){
                if(afd==null)throw new IOException("destination");
                try(OutputStream out=afd.createOutputStream()){
                    r.stream=in; r.sink=out;
                    long copied=AttachmentCopy.run(in,out,size,()->r.cancelled,
                        n->notice(r,"copying",n,size,false));
                    if(copied!=size)throw new IOException("source changed");
                    out.flush();
                }finally{r.stream=null;r.sink=null;}
            }
            if(r.cancelled)throw new AttachmentCopy.CancelledException();
            main.post(()->{
                if(active!=r||closed){
                    if(r.cancelled)new Thread(()->deleteCreatedDocument(destination),"rdfz-export-cleanup").start();
                    return;
                }
                // If cancelled exactly after provider close, keep no stale
                // success feedback; remove our newly created destination.
                if(r.cancelled){
                    worker.execute(()->{
                        boolean cleaned=deleteCreatedDocument(destination);
                        main.post(()->{if(active==r&&!closed){active=null;
                            if(cleaned)r.result.success(null);else r.result.error("partial_export","已取消，所选位置可能留有副本，请检查",null);
                        }});
                    });
                }else{active=null;r.result.success(true);}
            });
        }catch(Exception e){
            boolean cleaned=deleteCreatedDocument(destination);
            main.post(()->{if(active==r&&!closed){active=null;
                if(r.cancelled&&cleaned)r.result.success(null);
                else r.result.error("export_failed",cleaned?"另存失败，请重新选择保存位置":"另存未完成，所选位置可能留有不完整副本，请检查",null);
            }});
        }
    }
    // CREATE_DOCUMENT never overwrites an existing document; this only tries
    // to remove the just-created failed/cancelled output, not the source.
    private boolean deleteCreatedDocument(Uri uri){
        try{return DocumentsContract.deleteDocument(activity.getContentResolver(),uri);}
        catch(Exception ignored){return false;}
    }
    boolean onActivityResult(int requestCode,int resultCode,Intent data) {
        if(requestCode!=REQUEST&&requestCode!=EXPORT_REQUEST)return false;
        Request r=active;
        if(r==null || r.copying || r.exporting!=(requestCode==EXPORT_REQUEST))return true;
        if(resultCode!=Activity.RESULT_OK) { active=null;r.result.success(null);return true; }
        Uri uri=data==null?null:data.getData();
        // OEM/media pickers may place even a single selection in ClipData.
        if(uri==null&&data!=null){
            ClipData clip=data.getClipData();
            if(clip!=null&&clip.getItemCount()>0)uri=clip.getItemAt(0).getUri();
        }
        if(uri==null || !"content".equals(uri.getScheme())){
            active=null;r.result.error("picker_uri","系统没有返回可读取的文件，请重新选择",null);return true;
        }
        r.copying=true; final Uri selected=uri;
        if(r.exporting)worker.execute(()->exportCopy(r,selected));
        else worker.execute(()->read(r,selected));
        return true;
    }
    void cancel(Object raw,MethodChannel.Result result) {
        String id=raw instanceof Map?string((Map<?,?>)raw,"requestId"):null;
        Request r=active;
        if(r==null || id==null || !id.equals(r.id)) {result.success(false);return;}
        cancel(r);result.success(true);
    }
    private void cancel(Request r) {
        r.cancelled=true;
        // CancellationSignal can cross the provider binder; never do that or close
        // a blocked provider stream on the Android UI thread.
        try {interrupter.execute(()->{
            try{r.signal.cancel();}catch(Exception ignored){}
            InputStream s=r.stream;if(s!=null)try{s.close();}catch(Exception ignored){}
            OutputStream o=r.sink;if(o!=null)try{o.close();}catch(Exception ignored){}
        });}catch(RuntimeException ignored){}
    }
    boolean hasActiveCopy() {return active!=null;}
    void close() {
        closed=true;
        Request r=active;if(r!=null)cancel(r);
        active=null;
        worker.shutdown();interrupter.shutdown();
    }

    static String sanitizeName(String value) {
        if(value==null)value="附件";
        String out=value.replaceAll("[\\\\/\\p{Cntrl}\\u202A-\\u202E\\u2066-\\u2069]", "_").trim();
        if(out.isEmpty() || ".".equals(out) || "..".equals(out))out="附件";
        int count=out.codePointCount(0,out.length());
        if(count>100)out=out.substring(0,out.offsetByCodePoints(0,100));
        return out;
    }
    private static String cleanMime(String mime) {
        if(mime==null)return "application/octet-stream";
        mime=mime.toLowerCase(Locale.ROOT).trim();
        return mime.length()<=100&&mime.matches("[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+")?mime:"application/octet-stream";
    }
    private Info inspect(ContentResolver resolver,Uri uri) {
        Info info=new Info();
        try{info.mime=resolver.getType(uri);}catch(Exception ignored){}
        try(Cursor c=resolver.query(uri,new String[]{OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE},null,null,null)){
            if(c!=null&&c.moveToFirst()){
                int n=c.getColumnIndex(OpenableColumns.DISPLAY_NAME),s=c.getColumnIndex(OpenableColumns.SIZE);
                if(n>=0&&!c.isNull(n))info.name=c.getString(n);
                if(s>=0&&!c.isNull(s))info.size=c.getLong(s);
            }
        }catch(Exception ignored){}
        info.name=sanitizeName(info.name);
        info.mime=cleanMime(info.mime);
        return info;
    }
    private static File safeChildDirectory(File parent,String name)throws IOException {
        File f=new File(parent.getCanonicalFile(),name);
        if(!f.equals(f.getCanonicalFile()) || (!f.isDirectory()&&!f.mkdir()))throw new IOException("directory");
        return f;
    }
    private File publicDirectory()throws IOException {return safeChildDirectory(activity.getFilesDir(),"forum_media");}
    private File privateDirectory(String account)throws Exception {
        if(!validAccount(account))throw new IOException("owner");
        byte[] hash=MessageDigest.getInstance("SHA-256").digest(account.getBytes(StandardCharsets.UTF_8));
        StringBuilder key=new StringBuilder();for(byte b:hash)key.append(String.format(Locale.ROOT,"%02x",b&255));
        return safeChildDirectory(safeChildDirectory(activity.getNoBackupFilesDir(),"direct_attachments"),key.toString());
    }
    private void notice(Request r,String phase,long count,long total,boolean force) {
        if(r.id==null||r.cancelled||closed)return;
        long now=SystemClock.uptimeMillis();
        if(!force&&now-r.lastNotice<90)return;
        r.lastNotice=now;
        Map<String,Object> payload=new HashMap<>();
        payload.put("requestId",r.id);payload.put("phase",phase);payload.put("bytes",count);
        if(total>0)payload.put("total",total);
        main.post(()->{if(active==r&&!closed&&!r.cancelled)progress.invokeMethod("progress",payload);});
    }
    private static boolean starts(byte[] h,int...prefix){
        if(h.length<prefix.length)return false;
        for(int i=0;i<prefix.length;i++)if((h[i]&255)!=prefix[i])return false;
        return true;
    }
    private static byte[] header(File f)throws IOException{
        try(InputStream in=new FileInputStream(f)){
            byte[] h=new byte[32]; int pos=0,n;
            while(pos<h.length&&(n=in.read(h,pos,h.length-pos))>0)pos+=n;
            return Arrays.copyOf(h,pos);
        }
    }
    private static String videoSuffix(Info info,File f)throws IOException {
        String lower=info.name.toLowerCase(Locale.ROOT);
        for(String ext:new String[]{".mp4",".mov",".webm",".3gp",".mkv"})
            if(lower.endsWith(ext))return ext;
        switch(info.mime){
            case "video/mp4":case "application/mp4":return ".mp4";
            case "video/quicktime":case "video/x-quicktime":return ".mov";
            case "video/webm":return ".webm";
            case "video/3gpp":return ".3gp";
            case "video/x-matroska":return ".mkv";
            default:
                byte[] h=header(f);
                if(h.length>=8&&h[4]=='f'&&h[5]=='t'&&h[6]=='y'&&h[7]=='p')return ".mp4";
                if(starts(h,0x1A,0x45,0xDF,0xA3))return ".mkv";
                throw new ImportFailure("视频格式暂不支持预览，可选择「文件」保存原件");
        }
    }
    private static String validateVideo(File file)throws IOException {
        MediaMetadataRetriever md=new MediaMetadataRetriever();
        try{
            md.setDataSource(file.getAbsolutePath());
            if(!"yes".equalsIgnoreCase(md.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO)))
                throw new ImportFailure("不是可播放的视频，请重新选择或作为文件保存");
            long duration=Long.parseLong(md.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION));
            long width=Long.parseLong(md.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH));
            long height=Long.parseLong(md.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT));
            if(duration<=0||width<=0||height<=0)throw new ImportFailure("无法识别该视频");
            if(duration>AttachmentLimits.MAX_VIDEO_MS)throw new ImportFailure("视频预览支持3分钟以内，较长视频可作为文件保存");
            if(!AttachmentLimits.videoDimensions(width,height))
                throw new ImportFailure("视频画面超出预览规格（最长4096、约830万像素），可作为文件保存原件");
            // Keep the picker contract (one path) and existing ownership pattern.
            // The public filename carries the *display* dimensions so a cold
            // list can reserve its exact space before opening a decoder.
            String rotation=md.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION);
            boolean swap="90".equals(rotation)||"270".equals(rotation);
            return "--"+(swap?height:width)+"-"+(swap?width:height);
        }catch(RuntimeException ex){throw new ImportFailure("无法解码该视频，可作为文件保存原件");}
        finally{try{md.release();}catch(Exception ignored){}}
    }
    private static String photoSuffix(File source)throws IOException{
        return AttachmentLimits.photoSuffix(header(source));
    }
    // Keep JPEG/PNG/GIF/WebP source bytes (notably real animated GIF). For
    // HEIF/AVIF/etc unsupported by some Flutter codecs, decode on the native
    // background worker to a single bounded JPEG, preserving orientation.
    private static File validatePhoto(File source,Request r)throws IOException{
        boolean standard=photoSuffix(source)!=null;
        BitmapFactory.Options o=new BitmapFactory.Options();o.inJustDecodeBounds=true;
        BitmapFactory.decodeFile(source.getAbsolutePath(),o);
        if(o.outWidth<=0||o.outHeight<=0)throw new ImportFailure("无法识别图片，请选择 JPEG、PNG、GIF、WebP 或受支持的 HEIF");
        if((long)o.outWidth*o.outHeight>140_000_000L)throw new ImportFailure("图片像素过多，请先缩小或作为文件保存原件");
        if (r.backdrop) return staticBackdrop(source, o, r);
        if(standard)return source;
        if(Build.VERSION.SDK_INT<28)throw new ImportFailure("系统暂不支持此图片格式，可作为文件保存原件");
        File converted=File.createTempFile("convert",".part",source.getParentFile());
        Bitmap bitmap=null;
        try{
            bitmap=ImageDecoder.decodeBitmap(ImageDecoder.createSource(source),(decoder,info,src)->{
                int w=info.getSize().getWidth(),h0=info.getSize().getHeight();
                double scale=Math.min(1,Math.min(4096.0/Math.max(w,h0),Math.sqrt(8_000_000.0/((double)w*h0))));
                decoder.setTargetSize(Math.max(1,(int)(w*scale)),Math.max(1,(int)(h0*scale)));
                decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE);
            });
            if(r.cancelled)throw new AttachmentCopy.CancelledException();
            try(FileOutputStream out=new FileOutputStream(converted)){
                if(!bitmap.compress(Bitmap.CompressFormat.JPEG,91,out))throw new IOException("encode");
                out.getFD().sync();
            }
            if(!source.delete())throw new IOException("cleanup");
            return converted;
        }catch(AttachmentCopy.CancelledException ex){converted.delete();throw ex;}
        catch(Exception | OutOfMemoryError ex){converted.delete();throw new ImportFailure("图片转换失败，可作为文件保存原件");}
        finally{if(bitmap!=null)bitmap.recycle();}
    }
    // Use the same bounded, cancellable document picker as the composer.
    // Import only the first frame and drop original EXIF/GPS metadata.
    private static File staticBackdrop(File source, BitmapFactory.Options bounds,
                                       Request request) throws IOException {
        File outFile = File.createTempFile("convert", ".part", source.getParentFile());
        Bitmap image = null;
        boolean ready = false;
        try {
            if (Build.VERSION.SDK_INT >= 28) {
                image = ImageDecoder.decodeBitmap(ImageDecoder.createSource(source),
                        (decoder, info, src) -> {
                            int w = info.getSize().getWidth(), h = info.getSize().getHeight();
                            double scale = Math.min(1.0, 1920.0 / Math.max(w, h));
                            decoder.setTargetSize(Math.max(1, (int)(w * scale)),
                                    Math.max(1, (int)(h * scale)));
                            decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE);
                        });
            } else {
                BitmapFactory.Options opts = new BitmapFactory.Options();
                opts.inSampleSize = 1;
                while (Math.max(bounds.outWidth, bounds.outHeight) / opts.inSampleSize > 1920)
                    opts.inSampleSize *= 2;
                image = BitmapFactory.decodeFile(source.getAbsolutePath(), opts);
                if (image != null && Build.VERSION.SDK_INT >= 24) {
                    android.media.ExifInterface exif = new android.media.ExifInterface(source.getAbsolutePath());
                    int orientation = exif.getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1);
                    android.graphics.Matrix matrix = new android.graphics.Matrix();
                    switch (orientation) {
                        case 2: matrix.setScale(-1, 1); break;
                        case 3: matrix.setRotate(180); break;
                        case 4: matrix.setScale(1, -1); break;
                        case 5: matrix.setRotate(90); matrix.postScale(-1, 1); break;
                        case 6: matrix.setRotate(90); break;
                        case 7: matrix.setRotate(-90); matrix.postScale(-1, 1); break;
                        case 8: matrix.setRotate(-90); break;
                        default: break;
                    }
                    if (!matrix.isIdentity()) {
                        Bitmap rotated = Bitmap.createBitmap(image, 0, 0, image.getWidth(), image.getHeight(), matrix, true);
                        if (rotated != image) image.recycle();
                        image = rotated;
                    }
                }
            }
            if (image == null) throw new ImportFailure("无法读取背景照片，请换一张图片");
            if (request.cancelled) throw new AttachmentCopy.CancelledException();
            try (FileOutputStream output = new FileOutputStream(outFile)) {
                if (!image.compress(Bitmap.CompressFormat.JPEG, 90, output))
                    throw new IOException("backdrop encode");
                output.getFD().sync();
            }
            if (!source.delete()) throw new IOException("backdrop cleanup");
            ready = true;
            return outFile;
        } finally {
            if (image != null) image.recycle();
            if (!ready) outFile.delete();
        }
    }

    private void read(Request r,Uri uri){
        File staged=null,complete=null;
        try{
            if(r.cancelled)throw new AttachmentCopy.CancelledException();
            ContentResolver resolver=activity.getContentResolver();
            // Unknown SIZE is normal, particularly cloud-backed system providers.
            notice(r,"copying",0,-1,true);
            Info i=inspect(resolver,uri);
            long limit="photo".equals(r.kind)?PHOTO_LIMIT:"video".equals(r.kind)?VIDEO_LIMIT:FILE_LIMIT;
            if(i.size>limit)throw new AttachmentCopy.SizeException();
            if("file".equals(r.kind) &&
               (i.name.toLowerCase(Locale.ROOT).matches(".*\\.(apk|dex|exe|msi|scr|com|bat|cmd)$") ||
                "application/vnd.android.package-archive".equals(i.mime)))
                throw new ImportFailure("不支持安装包或可执行附件");
            File dir = r.backdrop ? safeChildDirectory(activity.getFilesDir(), "forum_backdrops")
                    : r.account == null ? publicDirectory() : privateDirectory(r.account);
            staged=File.createTempFile("import",".part",dir);
            final long total=i.size>0?i.size:-1;
            long bytes;
            // Cancellable descriptor opening, no persistable external grant and no
            // path lookup (SAF remote provider may return a pipe).
            try(AssetFileDescriptor afd=resolver.openAssetFileDescriptor(uri,"r",r.signal)){
                if(afd==null)throw new IOException("unreadable provider");
                try(InputStream in=afd.createInputStream();FileOutputStream out=new FileOutputStream(staged)){
                    r.stream=in;
                    bytes=AttachmentCopy.run(in,out,limit,()->r.cancelled,
                        n->notice(r,"copying",n,total,false));
                    out.getFD().sync();
                }finally{r.stream=null;}
            }
            if(r.cancelled)throw new AttachmentCopy.CancelledException();
            notice(r,"checking",bytes,bytes,true);
            String suffix=".bin", dimensions="";
            if("photo".equals(r.kind)){
                staged=validatePhoto(staged,r);suffix=photoSuffix(staged);
                if(suffix==null)throw new ImportFailure("无法识别图片格式");
                if(".jpg".equals(suffix))i.mime="image/jpeg";
                else if(".png".equals(suffix))i.mime="image/png";
                else if(".gif".equals(suffix))i.mime="image/gif";
                else if(".webp".equals(suffix))i.mime="image/webp";
            }
            else if("video".equals(r.kind)){suffix=videoSuffix(i,staged);dimensions=validateVideo(staged);}
            if(r.cancelled)throw new AttachmentCopy.CancelledException();
            if(r.account!=null){
                complete=new File(dir,UUID.randomUUID().toString().replace("-","")+suffix);
                if(complete.exists())throw new IOException("duplicate");
            } else{
                String serial=staged.getName().replaceFirst("^(import|convert)","").replaceFirst("\\.part$","");
                if(!serial.matches("[-0-9]+"))throw new IOException("temporary name");
                complete=new File(dir,r.kind+serial+dimensions+suffix);
                if(complete.exists())throw new IOException("duplicate");
            }
            if(!staged.renameTo(complete))throw new IOException("rename");
            staged=null;
            // Precompute a bounded poster for public videos while no decoder owns
            // their source. It is optional; failures must never discard a video.
            if(r.account==null&&"video".equals(r.kind)&&playback!=null&&!r.cancelled)
                try{playback.preparePoster(complete);}catch(OutOfMemoryError ignored){}
            if(r.cancelled)throw new AttachmentCopy.CancelledException();
            final Object value;
            if(r.account==null&&!"file".equals(r.kind))value=complete.getAbsolutePath();
            else{
                Map<String,Object> m=new HashMap<>();
                if(r.account==null)m.put("path",complete.getAbsolutePath());
                else {m.put("id",complete.getName());m.put("kind",r.kind);}
                m.put("name",i.name);
                m.put("mime",i.mime);
                m.put("bytes",complete.length());
                value=m;
            }
            final File committed=complete;
            if(closed){committed.delete();return;}
            main.post(()->{
                if(active!=r||closed||r.cancelled){
                    if(!worker.isShutdown()){
                        try{worker.execute(()->committed.delete());}
                        catch(java.util.concurrent.RejectedExecutionException ignored){committed.delete();}
                    }else committed.delete();
                    if(active==r&&!closed){active=null;r.result.success(null);}
                    return;
                }
                active=null;r.result.success(value);
            });
        }catch(Exception | OutOfMemoryError ex){
            if(staged!=null)staged.delete();if(complete!=null)complete.delete();
            final String error=ex instanceof ImportFailure?((ImportFailure)ex).message:
                ex instanceof AttachmentCopy.SizeException?("附件超出大小限制（"+("photo".equals(r.kind)?"40":"128")+" MB）"):
                ex instanceof OutOfMemoryError?"设备暂时内存不足，请选择较小附件":
                "读取附件失败，请检查文件可用性或选择其他文件";
            main.post(()->{
                if(active!=r||closed)return;active=null;
                if(r.cancelled||ex instanceof AttachmentCopy.CancelledException)r.result.success(null);
                else r.result.error("attachment_import",error,null);
            });
        }
    }

    // Private attachment IDs are generated only here, never used as public
    // file paths. No account-supplied directory names; reject traversal.
    private File privateFile(String account,String id)throws Exception{
        if(id==null||!id.matches("[a-f0-9]{32}\\.(img|jpg|jpeg|png|gif|webp|bin|mp4|mov|webm|3gp|mkv)"))throw new IOException("id");
        File dir=privateDirectory(account),f=new File(dir,id);
        if(!f.equals(f.getCanonicalFile()))throw new IOException("unsafe");
        return f;
    }
    File privateVideo(String account, String path) throws Exception {
        if (closed || !validAccount(account) || path == null) return null;
        File raw = new File(path);
        if (!raw.getName().matches("[a-f0-9]{32}[.](mp4|mov|webm|3gp|mkv)")) return null;
        File owned = privateFile(account, raw.getName());
        return raw.equals(owned) && owned.isFile() ? owned : null;
    }
    void privateOperation(String method,Object raw,MethodChannel.Result result){
        Map<?,?> args=raw instanceof Map?(Map<?,?>)raw:null;
        String account=string(args,"account"),id=string(args,"id");
        if(!validAccount(account)){result.error("private_attachment","当前账号不可用",null);return;}
        worker.execute(()->{
            try{
                Object answer=null;
                if("privateAttachmentPath".equals(method)){
                    File f=privateFile(account,id);
                    answer=f.isFile()?f.getAbsolutePath():null;
                }else if("discardPrivateAttachment".equals(method)){
                    File f=privateFile(account,id);
                    if(f.exists()&&!f.delete())throw new IOException("delete");
                }else if("prunePrivateAttachments".equals(method)){
                    Object list=args.get("keep");if(!(list instanceof List))throw new IOException("keep");
                    Set<String> keep=new HashSet<>();
                    for(Object item:(List<?>)list){if(!(item instanceof String))throw new IOException("keep");keep.add(privateFile(account,(String)item).getName());}
                    File[] files=privateDirectory(account).listFiles();if(files==null)throw new IOException("list");
                    for(File f:files){
                        String n=f.getName();
                        boolean stale= n.matches("(import|convert)[-0-9]+\\.part") &&
                            f.equals(f.getCanonicalFile()) && f.isFile();
                        boolean owned=n.matches("[a-f0-9]{32}\\.(img|jpg|jpeg|png|gif|webp|bin|mp4|mov|webm|3gp|mkv)")&&
                              privateFile(account,n).equals(f)&&f.isFile();
                        if(!keep.contains(n) && (owned || stale) && !f.delete())throw new IOException("prune");
                    }
                }
                final Object v=answer;main.post(()->result.success(v));
            }catch(Exception ex){main.post(()->result.error("private_attachment","本机附件处理失败",null));}
        });
    }
}
