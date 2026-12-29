package campus.rdfz.forum;
import android.content.*;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import java.util.HashMap;
import java.util.Map;
import android.media.*;
import android.os.*;
import io.flutter.plugin.common.*;
import java.io.*;
import java.util.Arrays;
import java.util.concurrent.Executor;

final class ForumMediaPlayback {
  private final Context context;
  private final AudioManager audio;
  private final MethodChannel channel;
  private final Executor io;
  private AudioFocusRequest request;
  private AudioManager.OnAudioFocusChangeListener listener;
  private boolean focused,registered;
  private final Handler main=new Handler(Looper.getMainLooper());
  ForumMediaPlayback(Context ctx,BinaryMessenger messenger,Executor io){
    context=ctx;this.io=io;audio=(AudioManager)ctx.getSystemService(Context.AUDIO_SERVICE);
    channel=new MethodChannel(messenger,"campus.media.playback");
    channel.setMethodCallHandler((call,result)->{
      switch(call.method){
        case "readDataSaver":
          result.success(ctx.getSharedPreferences("media_playback",Context.MODE_PRIVATE).getBoolean("dataSaver",false));break;
        case "setDataSaver":
          if(!(call.arguments instanceof Boolean)){result.error("preference","Invalid setting",null);break;}
          final boolean v=(Boolean)call.arguments;
          io.execute(()->{boolean ok=ctx.getSharedPreferences("media_playback",Context.MODE_PRIVATE).edit().putBoolean("dataSaver",v).commit();
            main.post(()->{if(ok)result.success(null);else result.error("preference","Save failed",null);});});break;
        case "requestFocus": result.success(acquire());break;
        case "abandonFocus": abandon();result.success(null);break;
        case "posterInfo":
          if(!(call.arguments instanceof String)){result.success(null);break;}
          final String path=(String)call.arguments;
          // Existing private cache only. Never extract a frame while video
          // playback owns the decoder.
          io.execute(()->{byte[] answer=null;
            try{File file=ownedVideo(path);
              if(file!=null){File jpg=posterFor(file);
                if(jpg.isFile()&&jpg.length()<512*1024){
                  try(InputStream in=new FileInputStream(jpg); ByteArrayOutputStream out=new ByteArrayOutputStream()){
                    byte[] buf=new byte[4096];int n;
                    while((n=in.read(buf))!=-1){out.write(buf,0,n);if(out.size()>512*1024)throw new IOException();}
                    answer=out.toByteArray();
                  }
                }
              }
            }catch(Exception ignored){}
            // Read only the JPEG header, on the existing I/O executor.
            // The player supplies authoritative dimensions once opened.
            Map<String,Object> info = new HashMap<>();
            if (answer != null) {
              BitmapFactory.Options options = new BitmapFactory.Options();
              options.inJustDecodeBounds = true;
              BitmapFactory.decodeByteArray(answer, 0, answer.length, options);
              if (options.outWidth > 0 && options.outHeight > 0) {
                info.put("ratio", (double) options.outWidth / options.outHeight);
                info.put("bytes", answer);
              }
            }
            main.post(()->result.success(info));
          });break;
        default:result.notImplemented();
      }
    });
  }
  private final BroadcastReceiver noisy=new BroadcastReceiver(){@Override public void onReceive(Context c,Intent i){
    if(AudioManager.ACTION_AUDIO_BECOMING_NOISY.equals(i.getAction()))lose();
  }};
  boolean acquire(){
    if(audio==null)return false;if(focused)return true;
    listener=change->{if(change<0)lose();};
    int granted;
    if(Build.VERSION.SDK_INT>=26){
      request=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
        .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
          .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build())
        .setAcceptsDelayedFocusGain(false).setWillPauseWhenDucked(true)
        .setOnAudioFocusChangeListener(listener,main).build();
      granted=audio.requestAudioFocus(request);
    }else granted=audio.requestAudioFocus(listener,AudioManager.STREAM_MUSIC,AudioManager.AUDIOFOCUS_GAIN);
    focused=granted==AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
    if(focused&&!registered){
      IntentFilter filter=new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY);
      if(Build.VERSION.SDK_INT>=33)context.registerReceiver(noisy,filter,Context.RECEIVER_NOT_EXPORTED);
      else context.registerReceiver(noisy,filter);registered=true;
    }
    return focused;
  }
  void lose(){if(focused){channel.invokeMethod("focusLost",null);abandon();}}
  void abandon(){
    if(audio!=null&&focused){if(Build.VERSION.SDK_INT>=26&&request!=null)audio.abandonAudioFocusRequest(request);
      else if(listener!=null)audio.abandonAudioFocus(listener);}
    focused=false;request=null;listener=null;
    if(registered){context.unregisterReceiver(noisy);registered=false;}
  }
  void close(){abandon();channel.setMethodCallHandler(null);}
  File ownedVideo(String path)throws IOException{
    File raw=new File(path),root=new File(context.getFilesDir().getCanonicalFile(),"forum_media");
    if(!root.equals(root.getCanonicalFile())||!raw.getName().matches("video[-0-9]+\\.(mp4|mov|webm|3gp|mkv)"))return null;
    File want=new File(root,raw.getName());return want.equals(raw.getCanonicalFile())&&want.isFile()?want:null;
  }
  File posterFor(File media)throws IOException{
    File dir=new File(context.getCacheDir().getCanonicalFile(),"video-posters");
    if(!dir.equals(dir.getCanonicalFile())||!dir.exists()&&!dir.mkdir())throw new IOException();
    return new File(dir,media.getName()+"-"+media.length()+"-"+media.lastModified()+".jpg");
  }
  void preparePoster(File original){
    File target=null;Bitmap frame=null,scaled=null;
    try{
      File media=ownedVideo(original.getAbsolutePath());if(media==null)return;target=posterFor(media);
      MediaMetadataRetriever m=new MediaMetadataRetriever();
      try{
        m.setDataSource(media.getAbsolutePath());
        int w=Integer.parseInt(m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH));
        int h=Integer.parseInt(m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT));
        // Android 23–26 cannot request a scaled poster; never allocate a
        // full 4K bitmap just for an optional thumbnail on those devices.
        if(Build.VERSION.SDK_INT<27&&(long)w*h>1920L*1080L)return;
        double f=Math.min(1,640.0/Math.max(w,h));
        frame=Build.VERSION.SDK_INT>=27?m.getScaledFrameAtTime(0,MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
          Math.max(1,(int)(w*f)),Math.max(1,(int)(h*f))):m.getFrameAtTime(0,MediaMetadataRetriever.OPTION_CLOSEST_SYNC);
      }finally{m.release();}
      if(frame==null)return;
      double f=Math.min(1,640.0/Math.max(frame.getWidth(),frame.getHeight()));
      scaled=Bitmap.createScaledBitmap(frame,Math.max(1,(int)(frame.getWidth()*f)),Math.max(1,(int)(frame.getHeight()*f)),true);
      try(FileOutputStream out=new FileOutputStream(target)){if(!scaled.compress(Bitmap.CompressFormat.JPEG,78,out))throw new IOException();}
      File[] files=target.getParentFile().listFiles((d,n)->n.endsWith(".jpg"));
      if(files!=null){Arrays.sort(files,(a,b)->Long.compare(b.lastModified(),a.lastModified()));long total=0;int count=0;
        for(File file:files){total+=file.length();if(total>16*1024*1024||++count>64)file.delete();}}
    }catch(Exception ignored){if(target!=null)target.delete();}
    finally{if(scaled!=null&&scaled!=frame)scaled.recycle();if(frame!=null)frame.recycle();}
  }
}
