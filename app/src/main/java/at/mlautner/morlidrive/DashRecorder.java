package at.mlautner.morlidrive;

import android.hardware.camera2.*;
import android.media.*;
import android.os.Handler;
import android.os.SystemClock;
import android.view.Surface;
import java.io.*;
import java.nio.ByteBuffer;
import java.util.Collections;

/** One silent AVC stream. Split on keyframes without closing the camera between clips. */
final class DashRecorder {
    interface Events {
        void opened();
        void started();
        void fail(String message);
    }
    static final long SEGMENT_US=60_000_000L;
    private final DashCameras.Lens lens;
    private final int angle;
    private final Handler worker;
    private final DashClips files;
    private final Events events;
    private CameraDevice camera;
    private CameraCaptureSession session;
    private MediaCodec encoder;
    private Surface surface;
    private MediaFormat format;
    private MediaMuxer mux;
    private int track,samples;
    private long firstUs,previousUs;
    private File current,previous;
    private boolean protect,closed,running;
    long lastFrame;

    DashRecorder(DashCameras.Lens lens,int rotation,Handler worker,DashClips files,Events events){
        this.lens=lens;this.angle=lens.rotation(rotation);this.worker=worker;this.files=files;this.events=events;
    }
    @android.annotation.SuppressLint("MissingPermission") // Checked before starting the foreground service.
    void open(CameraManager manager)throws CameraAccessException{
        manager.openCamera(lens.id,new CameraDevice.StateCallback(){
            public void onOpened(CameraDevice device){
                if(closed){device.close();return;}
                camera=device;
                events.opened();
            }
            public void onDisconnected(CameraDevice device){device.close();if(!closed)events.fail("Kamera getrennt");}
            public void onError(CameraDevice device,int code){device.close();if(!closed)events.fail("Kamera nicht verfügbar");}
        },worker);
    }
    void configure()throws IOException,CameraAccessException{
        MediaFormat f=MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC,lens.size.getWidth(),lens.size.getHeight());
        f.setInteger(MediaFormat.KEY_COLOR_FORMAT,MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface);
        f.setInteger(MediaFormat.KEY_BIT_RATE,4_000_000);
        f.setInteger(MediaFormat.KEY_FRAME_RATE,30);
        f.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL,1);
        encoder=MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC);
        encoder.setCallback(output,worker);
        encoder.configure(f,null,null,MediaCodec.CONFIGURE_FLAG_ENCODE);
        surface=encoder.createInputSurface();
        encoder.start();
        camera.createCaptureSession(Collections.singletonList(surface),new CameraCaptureSession.StateCallback(){
            public void onConfigured(CameraCaptureSession s){
                if(closed){s.close();return;}
                try{
                    session=s;
                    CaptureRequest.Builder request=camera.createCaptureRequest(CameraDevice.TEMPLATE_RECORD);
                    request.addTarget(surface);
                    session.setRepeatingRequest(request.build(),null,worker);
                }catch(CameraAccessException | RuntimeException e){events.fail("Aufnahme nicht möglich");}
            }
            public void onConfigureFailed(CameraCaptureSession s){
                s.close();
                if(!closed)events.fail("Kameraformat nicht unterstützt");
            }
        },worker);
    }
    private final MediaCodec.Callback output=new MediaCodec.Callback(){
        public void onInputBufferAvailable(MediaCodec codec,int i){}
        public void onOutputFormatChanged(MediaCodec codec,MediaFormat f){if(!closed)format=f;}
        public void onError(MediaCodec codec,MediaCodec.CodecException e){if(!closed)events.fail("Videoencoder nicht verfügbar");}
        public void onOutputBufferAvailable(MediaCodec codec,int index,MediaCodec.BufferInfo info){
            if(closed)return;
            try{
                try{
                    if(info.size>0 && (info.flags&MediaCodec.BUFFER_FLAG_CODEC_CONFIG)==0)
                        write(codec.getOutputBuffer(index),info);
                }finally{codec.releaseOutputBuffer(index,false);}
            }catch(RuntimeException | IOException error){events.fail("Video konnte nicht gespeichert werden");}
        }
    };
    static boolean boundary(boolean key,long first,long now){return key && now-first>=SEGMENT_US;}
    private void write(ByteBuffer data,MediaCodec.BufferInfo info)throws IOException{
        boolean key=(info.flags&MediaCodec.BUFFER_FLAG_KEY_FRAME)!=0;
        long pts=info.presentationTimeUs;
        if(mux!=null && boundary(key,firstUs,pts))finishClip();
        if(mux==null){
            if(!key || format==null)return;
            if(!files.space())throw new IOException("Speicher knapp");
            current=files.begin(lens.front);
            mux=new MediaMuxer(current.getAbsolutePath(),MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4);
            mux.setOrientationHint(angle);
            track=mux.addTrack(format);
            mux.start();
            firstUs=pts;previousUs=pts-1;samples=0;
        }
        if(pts<=previousUs)return;
        previousUs=pts;
        info.presentationTimeUs=pts-firstUs;
        mux.writeSampleData(track,data,info);
        samples++;
        lastFrame=SystemClock.elapsedRealtime();
        if(!running){running=true;events.started();}
    }
    void save()throws IOException{
        protect=true;
        if(previous!=null && previous.exists())previous=files.protect(previous);
    }
    private void finishClip()throws IOException{
        if(mux==null)return;
        MediaMuxer output=mux;
        mux=null;
        try{
            try{output.stop();}finally{output.release();}
            if(samples>0 && current.length()>0)previous=files.finish(current,protect);
        }finally{
            if(current!=null && current.exists())current.delete();
            current=null;samples=0;protect=false;
        }
    }
    boolean close(){
        if(closed)return true;
        closed=true;
        try{if(session!=null)session.close();}catch(RuntimeException ignored){}
        try{if(camera!=null)camera.close();}catch(RuntimeException ignored){}
        try{if(encoder!=null)encoder.release();}catch(RuntimeException ignored){}
        if(surface!=null)surface.release();
        try{finishClip();return true;}catch(IOException | RuntimeException failed){return false;}
    }
}
