package at.mlautner.morlidrive;

import android.app.Activity;
import android.content.*;
import android.content.pm.PackageManager;
import android.widget.Toast;
import java.lang.ref.WeakReference;

/** Main thread. One attempt per trip. A manual stop is respected until the next trip. */
final class DashAuto {
    private static WeakReference<Activity> visible=new WeakReference<>(null);
    private static long attempted;
    static void resume(Activity a){visible=new WeakReference<>(a);}
    static void pause(Activity a){if(visible.get()==a)visible.clear();}
    static boolean eligible(long trip,long previous,boolean enabled,boolean foreground){
        return enabled && foreground && trip>0 && previous!=trip;
    }
    static void tick(Context c){
        if(!DriveService.driving)return;
        long trip=DriveService.tripStarted;
        if(trip==attempted)return;
        Activity a=visible.get();
        if(!eligible(trip,attempted,DashBackup.prefs(c).getBoolean("auto",false),
                a!=null && !a.isFinishing() && !a.isDestroyed() && a.hasWindowFocus()))return;
        attempted=trip;
        if(DashcamService.active)return;
        if(a.checkSelfPermission(android.Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED){
            Toast.makeText(a,"Dashcam · Kamerazugriff im Stand freigeben",Toast.LENGTH_LONG).show();return;
        }
        try{
            int angle=a.getWindowManager().getDefaultDisplay().getRotation()*90;
            int mode=DashBackup.prefs(c).getInt("camera",DashCameras.FRONT);
            a.startForegroundService(new Intent(a,DashcamService.class).putExtra("mode",mode)
                    .putExtra("rotation",angle).putExtra("trip",trip));
        }catch(RuntimeException denied){
            Toast.makeText(a,"Dashcam konnte nicht gestartet werden.",Toast.LENGTH_LONG).show();
        }
    }
    static void end(Context c){
        attempted=0;
        if(DashcamService.automaticTrip!=0) c.stopService(new Intent(c,DashcamService.class));
    }
}
