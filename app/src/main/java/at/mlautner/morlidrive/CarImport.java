package at.mlautner.morlidrive;

import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.database.*;
import android.database.sqlite.SQLiteDatabase;
import android.net.Uri;
import android.os.*;
import android.view.WindowManager;
import android.widget.*;
import java.util.*;
import java.io.*;
import java.security.MessageDigest;
import java.util.concurrent.atomic.AtomicBoolean;

/** One-time local import into an empty CAR installation. Never accept arbitrary providers or paths. */
final class CarImport {
    private static final String OLD="at.mlautner.morlidrive.obdlab";
    private static final Uri SOURCE=Uri.parse("content://"+OLD+".transfer/");
    private static final String CERT="d20ef4293b9dd567f36144010426a3c35e9ceb4535f0fd42a4304a42ee03f70e";
    private static final AtomicBoolean busy=new AtomicBoolean();
    private static boolean trusted(Context c){
        if(Build.VERSION.SDK_INT<28 || !"at.mlautner.spurfalke.car".equals(c.getPackageName()))return false;
        PackageManager pm=c.getPackageManager();
        ProviderInfo info=pm.resolveContentProvider(SOURCE.getAuthority(),0);
        if(info==null || !OLD.equals(info.packageName))return false;
        byte[] cert=new byte[32];
        for(int i=0;i<32;i++)cert[i]=(byte)Integer.parseInt(CERT.substring(i*2,i*2+2),16);
        return pm.hasSigningCertificate(OLD,cert,PackageManager.CERT_INPUT_SHA256);
    }
    private static boolean fresh(Store db){
        if("true".equals(db.get("intro_seen","false")) || db.calibrated() || DriveService.running)return false;
        for(String table:Backup97.TABLES)
            if(db.sum("SELECT COUNT(*) FROM "+table)>("vehicles".equals(table)?1:0))return false;
        return true;
    }
    static void offer(MainActivity a,DriveUi ui,LinearLayout root,Store db){
        if(!trusted(a) || !fresh(db))return;
        LinearLayout box=ui.card(root,"Wechsel von CAR 0.9.30",DriveUi.GREEN);
        ui.add(box,ui.text("Übernahme zuerst in der Test-App unter Einstellungen › Daten und Hilfe freigeben. Fahrzeug, Fahrten, Tankbuch, Karten und API-Zugänge werden lokal kopiert.",14,DriveUi.TEXT));
        ui.action(box,"Testdaten übernehmen",DriveUi.GREEN,()->start(a,ui));
    }
    private static void start(MainActivity a,DriveUi ui){
        if(!busy.compareAndSet(false,true))return;
        LinearLayout box=ui.column();
        TextView state=ui.text("Freigabe prüfen …",15,DriveUi.TEXT);ui.add(box,state);
        AlertDialog dialog=new DriveDialog(a).setTitle("CAR übernehmen").setView(ui.scroll(box)).setCancelable(false).create();
        dialog.show();dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        int orientation=a.getRequestedOrientation();
        a.setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_LOCKED);
        new Thread(()->{
            String result;
            boolean ok=false;
            try(Store db=new Store(a)){
                if(!trusted(a) || !fresh(db))throw new SecurityException();
                ContentResolver r=a.getContentResolver();
                String[] files=require(r,"files").getStringArray("files");
                if(files==null)throw new IOException();
                File directory=new File(a.getFilesDir(),"navigation");
                if(!directory.isDirectory() && !directory.mkdirs())throw new IOException();
                for(int i=0;i<files.length;i++){
                    String label="Offline-Daten · "+(i+1)+" von "+files.length;
                    state.post(()->state.setText(label));
                    copy(r,directory,files[i]);
                }
                state.post(()->state.setText("Fahrzeug und Zugänge prüfen …"));
                Bundle secrets=require(r,"credentials");
                SQLiteDatabase out=db.getWritableDatabase();
                out.beginTransaction();
                int keys=0;
                try{
                    if(!fresh(db))throw new IOException();
                    for(String table:Backup97.TABLES)transfer(r,out,table);
                    transfer(r,out,"config");
                    if(!"true".equals(db.get("intro_seen","false")) || db.sum("SELECT COUNT(*) FROM trips WHERE ended IS NULL")!=0)
                        throw new IOException();
                    for(String service:new String[]{"paperless","dawarich","markers"}){
                        String token=secrets.getString(service,"");
                        if(token.isEmpty())continue;
                        String url=db.get(service.equals("markers")?"marks_url":service+"_url","");
                        if(url.isEmpty() || !url.equals(secrets.getString(service+"_url")))throw new IOException();
                        ApiCredentials vault=new ApiCredentials(a,service);
                        vault.save(url,token);
                        if(!token.equals(vault.load(url)))throw new IOException();
                        keys++;
                    }
                    SharedPreferences.Editor nav=a.getSharedPreferences("navigation_options",0).edit();
                    Bundle options=secrets.getBundle("nav");
                    if(options!=null)for(String key:options.keySet()){
                        Object v=options.get(key);
                        if(v instanceof Boolean)nav.putBoolean(key,(boolean)v);
                        if(v instanceof Integer)nav.putInt(key,(int)v);
                        if(v instanceof Float)nav.putFloat(key,(float)v);
                        if(v instanceof String)nav.putString(key,(String)v);
                    }
                    nav.apply();VehicleIdentity.enable(a,secrets.getBoolean("read_vin",true));
                    db.set("import_check",files.length+" Dateien · "+keys+(keys==1?" API-Zugang geprüft":" API-Zugänge geprüft"));
                    out.setTransactionSuccessful();
                }finally{out.endTransaction();secrets.clear();}
                try{require(r,"finish");}catch(Exception ignored){}
                result=db.get("import_check","Übernahme abgeschlossen");ok=true;
            }catch(SecurityException e){result="Bitte die Übernahme in der Test-App erneut freigeben.";}
            catch(Exception e){result="Übernahme nicht abgeschlossen. Freigabe und Speicherplatz prüfen.";}
            boolean success=ok;String message=result;
            busy.set(false);
            a.runOnUiThread(()->{
                if(a.isFinishing() || a.isDestroyed())return;
                dialog.dismiss();a.setRequestedOrientation(orientation);
                new DriveDialog(a).setTitle(success?"Übernahme abgeschlossen":"Übernahme pausiert")
                    .setMessage(message).setCancelable(false).setPositiveButton("OK",(d,i)->{
                        if(success){a.startActivity(new Intent(a,MainActivity.class));a.finish();}
                    }).show();
            });
        },"CAR-Import").start();
    }
    private static Bundle require(ContentResolver resolver,String op)throws IOException{
        Bundle b=resolver.call(SOURCE,op,null,null);
        if(b==null)throw new IOException();return b;
    }
    private static void transfer(ContentResolver r,SQLiteDatabase out,String table)throws IOException{
        try(Cursor c=r.query(Uri.withAppendedPath(SOURCE,table),null,null,null,null)){
            if(c==null)throw new IOException();
            out.delete(table,null,null);
            int copied=0;
            while(c.moveToNext()){
                ContentValues row=new ContentValues();
                for(int i=0;i<c.getColumnCount();i++){
                    String name=c.getColumnName(i);
                    switch(c.getType(i)){
                        case Cursor.FIELD_TYPE_NULL:row.putNull(name);break;
                        case Cursor.FIELD_TYPE_INTEGER:row.put(name,c.getLong(i));break;
                        case Cursor.FIELD_TYPE_FLOAT:row.put(name,c.getDouble(i));break;
                        case Cursor.FIELD_TYPE_BLOB:row.put(name,c.getBlob(i));break;
                        default:row.put(name,c.getString(i));
                    }
                }
                if("config".equals(table) && row.getAsString("k").startsWith("vin_") && !"vin_auto".equals(row.getAsString("k")))continue;
                out.insertOrThrow(table,null,row);copied++;
            }
            if(DatabaseUtils.queryNumEntries(out,table)!=copied)throw new IOException();
        }
    }
    private static void copy(ContentResolver r,File folder,String name)throws Exception{
        if(!name.matches("[a-zA-Z0-9_-]+\\.(map|poi|rd5|brf|dat)"))throw new IOException();
        File target=new File(folder,name),tmp=File.createTempFile("import-",".part",folder);
        byte[] bytes=new byte[262144];
        MessageDigest source=MessageDigest.getInstance("SHA-256"),dest=MessageDigest.getInstance("SHA-256");
        try{
            ParcelFileDescriptor fd=r.openFileDescriptor(Uri.withAppendedPath(SOURCE,name),"r");
            if(fd==null)throw new IOException();
            long expected=fd.getStatSize();
            try(InputStream in=new ParcelFileDescriptor.AutoCloseInputStream(fd);FileOutputStream out=new FileOutputStream(tmp)){
                if(expected<=0 || folder.getUsableSpace()<expected+16777216)throw new IOException();
                int n;
                while((n=in.read(bytes))!=-1){source.update(bytes,0,n);out.write(bytes,0,n);}
                out.getFD().sync();
            }
            if(tmp.length()!=expected)throw new IOException();
            try(InputStream in=new FileInputStream(tmp)){
                int n;while((n=in.read(bytes))!=-1)dest.update(bytes,0,n);
            }
            if(!MessageDigest.isEqual(source.digest(),dest.digest()) || !tmp.renameTo(target))throw new IOException();
        }finally{if(tmp.isFile())tmp.delete();}
    }
}
