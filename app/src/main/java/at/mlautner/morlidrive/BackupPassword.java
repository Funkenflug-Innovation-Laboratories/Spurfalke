package at.mlautner.morlidrive;

import android.app.AlertDialog;
import android.content.Context;
import android.graphics.Typeface;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.security.SecureRandom;
import java.util.Locale;

/** Short backup passwords also require a random recovery key kept in Android Keystore. */
final class BackupPassword {
    static final String HINT="Mindestens 4 Zeichen";
    private static final String BINDING="Spurfalke/mdbak/recovery/v1";
    private final ApiCredentials store;
    BackupPassword(Context context){store=new ApiCredentials(context,"backupRecovery");}

    static boolean valid(String password){
        return password.codePointCount(0,password.length())>=4 && !password.trim().isEmpty();
    }
    // Keep the original UTF-16 length rule for archives made by previous versions.
    static boolean needsKey(String password){return password.length()<12;}
    static String newKey(){
        byte[] random=new byte[16];
        new SecureRandom().nextBytes(random);
        StringBuilder text=new StringBuilder(32);
        for(byte b:random)text.append(String.format(Locale.ROOT,"%02X",b&255));
        return text.toString();
    }
    static String formatted(String key){
        StringBuilder text=new StringBuilder();
        for(int i=0;i<key.length();i+=4){
            if(i!=0)text.append(i%16==0?'\n':'-');
            text.append(key,i,i+4);
        }
        return text.toString();
    }
    static char[] resolve(String password,String recovery){
        if(!valid(password))throw new IllegalArgumentException(HINT);
        if(!needsKey(password))return password.toCharArray();
        String key=recovery.replaceAll("[\\s-]","").toUpperCase(Locale.ROOT);
        if(!key.matches("[0-9A-F]{32}"))throw new IllegalArgumentException("Wiederherstellungsschlüssel prüfen");
        return ("Spurfalke/1/"+key+"/"+password).toCharArray();
    }
    char[] unlock(String password,String supplied)throws Exception{
        if(needsKey(password) && supplied.trim().isEmpty())supplied=store.load(BINDING);
        return resolve(password,supplied);
    }

    /** Only the foreground setup flow may create a key, never a restore or a background job. */
    void prepare(MainActivity a,String password,Runnable ready){
        try{
            if(!needsKey(password) || !store.load(BINDING).isEmpty()){ready.run();return;}
            String key=newKey();
            show(a,key,()->{
                try{
                    store.save(BINDING,key);
                    if(!key.equals(store.load(BINDING)))throw new IllegalStateException();
                }catch(Exception e){a.toast("Schlüssel konnte nicht gespeichert werden");return;}
                ready.run();
            });
        }catch(Exception e){a.toast("Gespeicherter Schlüssel nicht lesbar");}
    }
    void addKeyButton(MainActivity a,DriveUi ui,LinearLayout box){
        try{
            if(store.load(BINDING).isEmpty())return;
            ui.action(box,"Wiederherstellungsschlüssel anzeigen",DriveUi.BLUE,()->{
                try{show(a,store.load(BINDING),null);}
                catch(Exception e){a.toast("Gespeicherter Schlüssel nicht lesbar");}
            });
        }catch(Exception e){ui.add(box,ui.text("Gespeicherter Schlüssel nicht lesbar",14,DriveUi.AMBER));}
    }
    private static void show(MainActivity a,String key,Runnable confirmed){
        DriveUi ui=new DriveUi(a);
        LinearLayout box=ui.column();
        ui.add(box,ui.text("Bewahre diesen Schlüssel getrennt vom Handy auf. Nach einem Handywechsel oder einer Neuinstallation brauchst du ihn zusätzlich zu deinem kurzen Sicherungspasswort.",15,DriveUi.TEXT));
        TextView value=ui.text(formatted(key),18,DriveUi.BLUE);
        value.setTypeface(Typeface.MONOSPACE);
        value.setSaveEnabled(false);
        ui.add(box,value);
        DriveDialog builder=new DriveDialog(a).setTitle("Wiederherstellungsschlüssel");
        builder.setView(ui.scroll(box)).setNegativeButton(confirmed==null?"Schließen":"Abbrechen",null);
        if(confirmed!=null)builder.setPositiveButton("Notiert",(d,i)->confirmed.run());
        AlertDialog dialog=builder.create();
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.setOnDismissListener(d->value.setText(""));
        dialog.show();
    }
}
