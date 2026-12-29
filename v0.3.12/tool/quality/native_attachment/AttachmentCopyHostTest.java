package campus.rdfz.forum;
import java.io.*;
import java.util.*;
import java.nio.file.*;
import java.util.concurrent.atomic.AtomicBoolean;

public class AttachmentCopyHostTest {
    static void check(boolean ok, String name) {if(!ok)throw new AssertionError(name);System.out.println("PASS "+name);}
    public static void main(String[] args)throws Exception{
        byte[] actual=new byte[256*1024+13];new Random(17).nextBytes(actual);
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        List<Long> notices=new ArrayList<>();
        long copied=AttachmentCopy.run(new ByteArrayInputStream(actual),out,actual.length,()->false,notices::add);
        check(copied==actual.length&&Arrays.equals(actual,out.toByteArray())&&notices.get(notices.size()-1)==actual.length,"actual stream bytes, true total, exact size boundary");
        check(notices.size()>=4 && notices.stream().distinct().count()==notices.size(),"strictly increasing progress counts");
        boolean oversized=false;try{AttachmentCopy.run(new ByteArrayInputStream(actual),new ByteArrayOutputStream(),actual.length-1,()->false,n->{});}
        catch(AttachmentCopy.SizeException e){oversized=true;}
        check(oversized,"oversize detected from streaming counts, not provider SIZE");
        AtomicBoolean c=new AtomicBoolean(false);boolean cancelled=false;
        out.reset();
        try{AttachmentCopy.run(new ByteArrayInputStream(actual),out,actual.length,c::get,n->c.set(true));}
        catch(AttachmentCopy.CancelledException ex){cancelled=true;}
        check(cancelled&&out.size()==64*1024,"mid-copy cancellation stops further writes");
        boolean empty=false;try{AttachmentCopy.run(new ByteArrayInputStream(new byte[0]),out,5,()->false,n->{});}
        catch(IOException ex){empty=true;}
        check(empty,"empty input rejected");
        ByteArrayInputStream zero=new ByteArrayInputStream(new byte[]{1,2,3}){
            private boolean first=true;
            @Override public int read(byte[] b,int off,int len){if(first){first=false;return 0;}return super.read(b,off,len);}
        };
        out.reset();
        check(AttachmentCopy.run(zero,out,3,()->false,n->{})==3&&Arrays.equals(out.toByteArray(),new byte[]{1,2,3}),"zero read provider cannot busy-spin");
        boolean readFail=false;
        InputStream bad=new InputStream(){public int read()throws IOException{throw new IOException("provider dropped");}};
        try{AttachmentCopy.run(bad,out,3,()->false,n->{});}catch(IOException ex){readFail=true;}
        check(readFail,"provider I/O failure propagated, never success");
        check(AttachmentLimits.videoDimensions(1080,2400) && AttachmentLimits.videoDimensions(2400,1080),
            "true 20:9 1080x2400 portrait and landscape admitted");
        check(AttachmentLimits.videoDimensions(3840,2160) && AttachmentLimits.videoDimensions(1440,3200),
            "normal 4K and 20:9 high-resolution bounds admitted");
        check(!AttachmentLimits.videoDimensions(4097,1080) && !AttachmentLimits.videoDimensions(4096,2160) &&
              !AttachmentLimits.videoDimensions(0,100) && !AttachmentLimits.videoDimensions(Long.MAX_VALUE,Long.MAX_VALUE),
            "reject over-edge or over-pixel or invalid dimensions without overflow");
        check(".jpg".equals(AttachmentLimits.photoSuffix(Files.readAllBytes(Paths.get("assets/campus.jpg")))) &&
            ".gif".equals(AttachmentLimits.photoSuffix(Files.readAllBytes(Paths.get("test/fixtures/v4_media/bounce.gif")))),
            "actual JPEG and original animated GIF bytes select correct decoder suffix");
        check(".png".equals(AttachmentLimits.photoSuffix(new byte[]{(byte)0x89,0x50,0x4e,0x47})) &&
            ".webp".equals(AttachmentLimits.photoSuffix(new byte[]{'R','I','F','F',0,0,0,0,'W','E','B','P'})) &&
            AttachmentLimits.photoSuffix(new byte[]{'P','D','F'})==null,
            "PNG/WebP signature recognized, arbitrary document is not a photo");
    }
}
