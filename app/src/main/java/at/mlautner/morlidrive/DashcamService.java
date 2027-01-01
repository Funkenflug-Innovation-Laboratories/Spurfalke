package at.mlautner.morlidrive;

import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.hardware.camera2.*;
import android.os.*;
import java.io.IOException;
import java.util.ArrayList;

/** Manual or opt-in trip recording from a visible activity. No microphone. */
public final class DashcamService extends Service implements DashRecorder.Events {
    static final String STOP="stop-camera",SAVE="keep-scene",CHANNEL="dashcam";
    static volatile boolean active;
    static volatile String status="Bereit";
    static volatile int mode;
    static volatile long since;
    static volatile long automaticTrip;
    static volatile int libraryChange;
    private static final int NOTICE=38;
    private final ArrayList<DashRecorder> tracks=new ArrayList<>();
    private HandlerThread thread;
    private Handler worker;
    private boolean ended;
    private int openCount,readyCount;
    private DashClips files;
    private long launching;

    public IBinder onBind(Intent intent){return null;}
    private Notification notice(){
        Intent screen=new Intent(this,DashcamActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
        int flags=PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT;
        return new Notification.Builder(this,CHANNEL).setSmallIcon(R.drawable.ic_dashcam)
                .setContentTitle("Spurfalke · Dashcam")
                .setContentText(DashCameras.LABEL[mode]+" · "+status)
                .setOnlyAlertOnce(true).setOngoing(true)
                .setContentIntent(PendingIntent.getActivity(this,0,screen,flags))
                .addAction(new Notification.Action.Builder((android.graphics.drawable.Icon)null,"Sichern",
                    PendingIntent.getService(this,1,new Intent(this,DashcamService.class).setAction(SAVE),flags)).build())
                .addAction(new Notification.Action.Builder((android.graphics.drawable.Icon)null,"Stopp",
                    PendingIntent.getService(this,2,new Intent(this,DashcamService.class).setAction(STOP),flags)).build())
                .build();
    }
    private void update(String text){
        status=text;
        try{getSystemService(NotificationManager.class).notify(NOTICE,notice());}
        catch(SecurityException ignored){/* Stop is also available on the dashcam page. */}
    }
    @Override public int onStartCommand(Intent intent,int flags,int startId){
        String action=intent==null?null:intent.getAction();
        if(STOP.equals(action) || SAVE.equals(action)){
            if(worker==null)stopSelf();
            else if(STOP.equals(action))worker.post(()->fail("Aufnahme beendet"));
            else worker.post(this::save);
            return START_NOT_STICKY;
        }
        if(active)return START_NOT_STICKY;
        long trip=intent==null?0:intent.getLongExtra("trip",0);
        if(trip!=0 && (!DriveService.driving || trip!=DriveService.tripStarted || !DashBackup.prefs(this).getBoolean("auto",false))){
            stopSelf();return START_NOT_STICKY;
        }
        int choice=intent==null?-1:intent.getIntExtra("mode",-1);
        if(choice<0 || choice>2 || checkSelfPermission(android.Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED){
            status="Kamerazugriff fehlt";stopSelf();return START_NOT_STICKY;
        }
        mode=choice;status="Kamera startet …";since=0;
        try{
            NotificationManager manager=getSystemService(NotificationManager.class);
            manager.createNotificationChannel(new NotificationChannel(CHANNEL,"Dashcam",NotificationManager.IMPORTANCE_LOW));
            if(Build.VERSION.SDK_INT>=30)startForeground(NOTICE,notice(),ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA);
            else startForeground(NOTICE,notice());
        }catch(RuntimeException denied){status="Kamera im Vordergrund starten";stopSelf();return START_NOT_STICKY;}
        automaticTrip=trip;active=true;
        thread=new HandlerThread("Dashcam");
        thread.start();worker=new Handler(thread.getLooper());
        int rotation=intent.getIntExtra("rotation",0);
        worker.post(()->start(rotation));
        return START_NOT_STICKY;
    }
    private void start(int rotation){
        if(ended)return;
        try{
            files=new DashClips(getNoBackupFilesDir(),getApplicationContext());files.prepare();
            CameraManager manager=getSystemService(CameraManager.class);
            DashCameras cameras=DashCameras.find(manager);
            if(!cameras.available(mode)){fail("Kamerawahl nicht verfügbar");return;}
            for(DashCameras.Lens lens:cameras.choices[mode])tracks.add(new DashRecorder(lens,rotation,worker,files,this));
            launching=SystemClock.elapsedRealtime();
            worker.postDelayed(this::watch,2000);
            for(DashRecorder r:tracks)r.open(manager);
        }catch(IOException e){fail("Zu wenig Speicher oder kein Dateizugriff");}
        catch(CameraAccessException | RuntimeException e){fail("Kamerazugriff fehlgeschlagen");}
    }
    private void watch(){
        if(ended)return;
        if(automaticTrip!=0 && (!DriveService.driving || automaticTrip!=DriveService.tripStarted
                || !DashBackup.prefs(this).getBoolean("auto",false))){fail("Automatik beendet");return;}
        long now=SystemClock.elapsedRealtime();
        if(!files.space()){fail("Speicher knapp · Aufnahme gestoppt");return;}
        for(DashRecorder r:tracks)if(now-(r.lastFrame>0?r.lastFrame:launching)>10000){
            fail("Kein Kamerabild · Aufnahme gestoppt");return;
        }
        worker.postDelayed(this::watch,2000);
    }
    public void opened(){
        // All devices in the concurrent pair must be open before configuring either.
        if(ended || ++openCount!=tracks.size())return;
        try{for(DashRecorder r:tracks)r.configure();}
        catch(CameraAccessException | IOException | RuntimeException e){fail("Kameramodus nicht unterstützt");}
    }
    public void started(){
        if(ended || ++readyCount!=tracks.size())return;
        since=SystemClock.elapsedRealtime();
        update("Aufnahme läuft");
    }
    private void save(){
        if(ended || since==0)return;
        try{
            for(DashRecorder r:tracks)r.save();
            libraryChange++;
            update("Szene geschützt · Aufnahme läuft");
            worker.postDelayed(()->{if(!ended)update("Aufnahme läuft");},4000);
        }catch(IOException unavailable){update("Sichern fehlgeschlagen · Aufnahme läuft");}
    }
    public void fail(String reason){
        if(ended)return;
        ended=true;
        for(DashRecorder r:tracks)if(!r.close())reason="Letzter Clip unvollständig";
        tracks.clear();
        status=reason;since=0;libraryChange++;
        stopSelf();
    }
    @Override public void onDestroy(){
        if(worker!=null){
            worker.post(()->{if(!ended)fail("Aufnahme beendet");});
            thread.quitSafely();
        }
        active=false;automaticTrip=0;
        stopForeground(STOP_FOREGROUND_REMOVE);
        super.onDestroy();
    }
}
