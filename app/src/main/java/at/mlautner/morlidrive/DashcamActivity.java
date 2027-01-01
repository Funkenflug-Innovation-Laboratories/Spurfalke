package at.mlautner.morlidrive;

import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.hardware.camera2.CameraManager;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.text.SimpleDateFormat;
import java.util.*;
import static at.mlautner.morlidrive.DriveUi.*;

public final class DashcamActivity extends Activity {
    private static final int CAMERA=30,EXPORT=31,AUTO_CAMERA=32;
    private DriveUi ui;
    private DashCameras cameras;
    private DashClips files;
    private final Handler timer=new Handler(Looper.getMainLooper());
    private LinearLayout library,choices;
    private TextView state,time,availability,libraryTitle;
    private Button record,save;
    private Switch automatic,backup;
    private TextView backupState;
    private int selected=-1,revision=-1;
    private boolean previous;
    private File export;
    private long nextList;

    static void open(Activity a){
        if(NavTools.locked(a) && !DashcamService.active){
            Toast.makeText(a,"Dashcam bitte im Stand öffnen.",Toast.LENGTH_SHORT).show();return;
        }
        a.startActivity(new Intent(a,DashcamActivity.class));
    }
    private void note(String text){Toast.makeText(this,text,Toast.LENGTH_LONG).show();}
    @Override public void onCreate(Bundle bundle){
        super.onCreate(bundle);
        ui=new DriveUi(this);
        files=new DashClips(getNoBackupFilesDir());
        selected=DashBackup.prefs(this).getInt("camera",DashCameras.FRONT);
        if(bundle!=null){
            selected=bundle.getInt("camera",-1);
            String name=bundle.getString("clip","");
            for(File f:files.list())if(f.getName().equals(name))export=f;
        }
        LinearLayout page=ui.column(),head=ui.row();
        head.addView(ui.title("Dashcam",29,TEXT),new LinearLayout.LayoutParams(0,-2,1));
        head.addView(ui.link("Zurück",this::finish),-2,-2);
        page.addView(head,-1,ui.dp(60));
        LinearLayout live=ui.column();
        live.setBackground(ui.panel(SURFACE,24,0));
        live.setPadding(ui.dp(15),ui.dp(12),ui.dp(15),ui.dp(16));
        page.addView(live,-1,-2);
        state=ui.title("",16,ACCENT);
        state.setGravity(Gravity.CENTER);
        state.setCompoundDrawablePadding(ui.dp(6));
        ui.add(live,state);
        time=ui.title("",38,TEXT);time.setGravity(Gravity.CENTER);
        time.setFontFeatureSettings("tnum");ui.add(live,time);
        TextView muted=ui.text("MP4    ·    Ohne Ton",13,MUTED);
        muted.setGravity(Gravity.CENTER);ui.add(live,muted);
        choices=ui.row();ui.add(live,choices);
        availability=ui.text("",13,MUTED);ui.add(live,availability);
        record=ui.button("Aufnahme starten",RED,true,this::record);
        record.setMinHeight(ui.dp(56));ui.add(live,record);
        save=ui.button("Szene sichern",ACCENT,false,()->command(DashcamService.SAVE));
        ui.add(live,save);
        LinearLayout settings=ui.card(page,"Fahrt und Sicherung",TEXT);
        automatic=toggle(settings,R.string.dash_automatic,DashBackup.prefs(this).getBoolean("auto",false));
        automatic.setOnClickListener(v->{
            if(!automatic.isChecked()){setAutomatic(false);return;}
            automatic.setChecked(false);
            if(VehicleDashboard.moving() || DriveService.driving){note("Automatik bitte vor der Fahrt einschalten.");return;}
            if(checkSelfPermission(android.Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED){
                requestPermissions(new String[]{android.Manifest.permission.CAMERA},AUTO_CAMERA);return;
            }
            if(!cameras.available(selected)){note("Kamera nicht verfügbar");return;}
            setAutomatic(true);
        });
        ui.add(settings,ui.text("Startet mit der gewählten Kamera, sobald Spurfalke eine Fahrt erkennt und sichtbar ist. Die automatische Aufnahme endet mit der Fahrt. Stopp gilt bis zur nächsten Fahrt.",14,MUTED));
        backup=toggle(settings,R.string.dash_upload,DashBackup.enabled(this));
        backup.setOnClickListener(v->{
            if(backup.isChecked()){
                backup.setChecked(false);
                new DriveDialog(this).setTitle("Alle neuen Clips sichern?")
                        .setMessage("Spurfalke überträgt neue MP4-Dateien im gespeicherten Heim-WLAN in den NAS-Unterordner Dashcam. Wer dort Leserechte hat, kann die Videos ansehen. Ausstehende Clips bleiben bis zur Prüfung auf dem Handy und brauchen Speicherplatz.")
                        .setPositiveButton("Einschalten",(d,i)->{DashBackup.enable(this,true);backup.setChecked(true);list();})
                        .setNegativeButton("Abbrechen",null).show();
            }else{DashBackup.enable(this,false);list();}
        });
        backupState=ui.text("",14,MUTED);ui.add(settings,backupState);
        ui.action(settings,"NAS erneut versuchen",ACCENT,()->{
            if(!DashBackup.enabled(this)){note("NAS-Übertragung ist aus.");return;}
            if(!NasJob.prefs(this).getBoolean("on",false)){note("Bitte die automatische NAS-Sicherung einrichten.");return;}
            DashBackup.schedule(this,true);note("Übertragung eingeplant");
        });
        ui.add(page,ui.text("Pro Kamera bleiben die letzten drei Minutenclips, zusätzlich geschützte und ausstehende Clips. „Szene sichern“ schützt den vorherigen und den laufenden Clip. Bei knappem Speicher stoppt die Aufnahme.",14,MUTED));
        ui.add(page,ui.text("Nur im Stand einrichten. Privatsphäre und örtliche Regeln beachten.",13,MUTED));
        libraryTitle=ui.title("Aufnahmen",21,TEXT);
        libraryTitle.setPadding(0,ui.dp(11),0,0);ui.add(page,libraryTitle);
        library=ui.column();ui.add(page,library);
        ScrollView scroll=ui.scroll(page);
        scroll.setBackground(ui.look.backdrop());
        scroll.setOnApplyWindowInsetsListener((v,insets)->{
            v.setPadding(ui.dp(16)+insets.getSystemWindowInsetLeft(),ui.dp(8)+insets.getSystemWindowInsetTop(),
                    ui.dp(16)+insets.getSystemWindowInsetRight(),ui.dp(22)+insets.getSystemWindowInsetBottom());
            return insets;
        });
        setContentView(scroll);
    }
    private Switch toggle(LinearLayout box,int label,boolean on){
        Switch s=new Switch(this);s.setText(label);s.setChecked(on);s.setTextColor(TEXT);s.setMinHeight(ui.dp(48));
        ui.add(box,s);return s;
    }
    private void setAutomatic(boolean on){
        automatic.setChecked(on);
        DashBackup.prefs(this).edit().putBoolean("auto",on).putInt("camera",selected).apply();
        if(!on && DashcamService.automaticTrip!=0)command(DashcamService.STOP);
    }
    @Override protected void onSaveInstanceState(Bundle out){
        super.onSaveInstanceState(out);
        out.putInt("camera",selected);
        if(export!=null)out.putString("clip",export.getName());
    }
    @Override public void onResume(){
        super.onResume();
        DashAuto.resume(this);
        cameras=DashCameras.find(getSystemService(CameraManager.class));
        if(DashcamService.active)selected=DashcamService.mode;
        else if(!cameras.available(selected))selected=cameras.available(DashCameras.FRONT)?DashCameras.FRONT:cameras.first();
        backup.setChecked(DashBackup.enabled(this));
        options();nextList=0;refresh.run();
    }
    @Override public void onPause(){DashAuto.pause(this);timer.removeCallbacks(refresh);super.onPause();}
    private void options(){
        choices.removeAllViews();
        for(int i=0;i<3;i++){
            if(!cameras.available(i))continue;
            int mode=i;
            Button b=ui.button(DashCameras.LABEL[i],selected==i?ACCENT:TEXT,selected==i,()->{
                selected=mode;DashBackup.prefs(this).edit().putInt("camera",mode).apply();options();
            });
            b.setTextSize(13);
            b.setEnabled(!DashcamService.active);
            LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(0,-2,1);
            p.setMargins(ui.dp(2),ui.dp(7),ui.dp(2),0);
            choices.addView(b,p);
        }
        String text=selected<0?"Keine passende Kamera gefunden.":cameras.available(2)?
                "Beide Kameras sind gleichzeitig möglich. Jede bekommt eine eigene Datei.":
                "Dieses Gerät unterstützt nur eine Kamera zur selben Zeit.";
        if(Build.VERSION.SDK_INT>=33 && !getSystemService(NotificationManager.class).areNotificationsEnabled())
            text+=" Benachrichtigungen sind aus. Zum Stoppen hierher zurückkehren.";
        availability.setText(text);
    }
    private void command(String action){
        if(DashcamService.active)startService(new Intent(this,DashcamService.class).setAction(action));
    }
    private void record(){
        if(DashcamService.active){command(DashcamService.STOP);return;}
        if(VehicleDashboard.moving()){note("Aufnahme im Stand starten.");return;}
        if(checkSelfPermission(android.Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED){
            requestPermissions(new String[]{android.Manifest.permission.CAMERA},CAMERA);return;
        }
        if(!cameras.available(selected)){note("Kamera nicht verfügbar");return;}
        int angle=getWindowManager().getDefaultDisplay().getRotation()*90;
        try{
            startForegroundService(new Intent(this,DashcamService.class).putExtra("mode",selected).putExtra("rotation",angle));
            record.setEnabled(false);
        }catch(RuntimeException denied){note("Kamera konnte nicht gestartet werden.");}
    }
    @Override public void onRequestPermissionsResult(int code,String[] permissions,int[] results){
        super.onRequestPermissionsResult(code,permissions,results);
        if(code!=CAMERA && code!=AUTO_CAMERA)return;
        if(results.length==0 || results[0]!=PackageManager.PERMISSION_GRANTED){note("Die Dashcam braucht Kamerazugriff.");return;}
        cameras=DashCameras.find(getSystemService(CameraManager.class));
        if(!cameras.available(selected))selected=cameras.available(DashCameras.FRONT)?DashCameras.FRONT:cameras.first();
        options();
        if(code==AUTO_CAMERA){
            if(selected>=0 && !DriveService.driving && !VehicleDashboard.moving())setAutomatic(true);
            else note("Kamera und Fahrtstatus prüfen.");
            return;
        }
        if(selected>=0 && !DashcamService.active)record();
    }
    private final Runnable refresh=new Runnable(){
        public void run(){
            long now=SystemClock.elapsedRealtime();
            boolean active=DashcamService.active;
            long started=DashcamService.since;
            if(previous!=active){previous=active;options();nextList=0;}
            state.setTextColor(active?RED:ui.look.accent);
            updateText(state,(active?"●  ":"")+DashcamService.status);
            long seconds=active && started>0?(now-started)/1000:0;
            updateText(time,String.format(Locale.ROOT,"%02d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60));
            updateText(record,active?"Aufnahme stoppen":"Aufnahme starten");
            record.setEnabled(active || cameras.available(selected) || checkSelfPermission(android.Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED);
            save.setVisibility(active && started>0?View.VISIBLE:View.GONE);
            if(now>=nextList || revision!=DashcamService.libraryChange)list();
            timer.postDelayed(this,500);
        }
    };
    private String title(File f){
        return new SimpleDateFormat("dd.MM. · HH:mm:ss",Locale.GERMANY).format(new Date(DashClips.time(f)))+
                "  ·  "+(DashClips.front(f)?"Front":"Hinten");
    }
    private void list(){
        library.removeAllViews();
        List<File> clips=files.list();
        int waiting=0;
        for(File f:clips)if(DashClips.pending(f))waiting++;
        String message=!DashBackup.enabled(this)?"NAS-Übertragung aus":
                !NasJob.prefs(this).getBoolean("on",false)?"Zuerst unter Einstellungen die automatische NAS-Sicherung einrichten.":
                DashBackup.prefs(this).getString("status","Nur im Heim-WLAN · Ordner Dashcam");
        updateText(backupState,message+(waiting>0?" · "+waiting+" ausstehend":""));
        libraryTitle.setText(getString(R.string.dash_count,clips.size()));
        if(clips.isEmpty())ui.add(library,ui.text("Abgeschlossene Clips erscheinen hier.",14,MUTED));
        for(File f:clips){
            Button row=ui.button(title(f)+(DashClips.saved(f)?"  ·  geschützt":"")+(DashClips.pending(f)?"  ·  wartet":""),DashClips.saved(f)?ACCENT:TEXT,false,()->menu(f));
            row.setTextSize(14);row.setMaxLines(2);ui.add(library,row);
        }
        nextList=SystemClock.elapsedRealtime()+5000;revision=DashcamService.libraryChange;
    }
    private void menu(File file){
        if(VehicleDashboard.moving()){note("Aufnahmen bitte im Stand ansehen.");return;}
        if(!file.exists()){list();return;}
        String[] items=DashClips.saved(file)?new String[]{"Abspielen","Exportieren","Löschen"}:
                new String[]{"Abspielen","Exportieren","Löschen","Dauerhaft sichern"};
        new DriveDialog(this).setTitle(title(file)).setItems(items,(d,i)->{
            if(!file.exists()){note("Clip nicht mehr vorhanden.");list();return;}
            if(i==0)play(file);
            else if(i==1){
                try{
                    export=file;
                    startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).setType("video/mp4")
                            .addCategory(Intent.CATEGORY_OPENABLE).putExtra(Intent.EXTRA_TITLE,DashClips.name(export)),EXPORT);
                }catch(ActivityNotFoundException e){note("Export nicht verfügbar");}
            }else if(i==2){
                new DriveDialog(this).setTitle("Clip löschen?").setMessage(title(file)+(DashClips.pending(file)?" · Die NAS-Sicherung steht noch aus.":""))
                        .setNegativeButton("Abbrechen",null).setPositiveButton("Löschen",(dialog,n)->{
                            if(!DashClips.remove(file))note("Clip nicht gefunden");list();
                        }).show();
            }else{
                try{files.protect(file);}catch(IOException e){note("Clip nicht mehr vorhanden.");}
                list();
            }
        }).show();
    }
    private void play(File file){
        VideoView video=new VideoView(this);
        MediaController controls=new MediaController(this);
        video.setMediaController(controls);
        AlertDialog d=new DriveDialog(this).setTitle(title(file)).setView(video).setNegativeButton("Schließen",null).show();
        d.setOnDismissListener(dialog->video.stopPlayback());
        video.setOnErrorListener((v,what,extra)->{note("Video nicht lesbar");d.dismiss();return true;});
        video.setVideoPath(file.getAbsolutePath());video.start();
    }
    @Override protected void onActivityResult(int code,int result,Intent data){
        super.onActivityResult(code,result,data);
        if(code!=EXPORT || result!=RESULT_OK || export==null || data==null || data.getData()==null)return;
        File file=export;
        Uri uri=data.getData();
        new Thread(()->{
            try(InputStream in=new FileInputStream(file);OutputStream out=getContentResolver().openOutputStream(uri,"w")){
                if(out==null)throw new IOException();
                byte[] buffer=new byte[65536];
                for(int n;(n=in.read(buffer))!=-1;)out.write(buffer,0,n);
            }catch(IOException | RuntimeException e){runOnUiThread(()->note("Export fehlgeschlagen"));return;}
            runOnUiThread(()->note("Clip exportiert"));
        },"Clip-Export").start();
    }
}
