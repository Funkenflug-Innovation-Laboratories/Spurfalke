package at.mlautner.morlidrive;

import android.app.Activity;
import android.view.View;
import android.view.WindowManager;
import android.widget.*;
import java.io.*;
import java.util.Locale;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class BackupPasswordTest {
    @Test public void acceptsFourCharactersAndPreservesLegacyPasswords(){
        assertFalse(BackupPassword.valid("123"));
        assertFalse(BackupPassword.valid("    "));
        assertFalse(BackupPassword.valid("ab🚗"));
        for(String p:new String[]{"0482","ÖlAb","a42X","🚗abc"}){
            assertTrue(BackupPassword.valid(p));
            assertThrows(IllegalArgumentException.class,()->BackupPassword.resolve(p,""));
        }
        for(String p:new String[]{"old password","123456789012","🚗🚗🚗🚗🚗🚗"}){
            assertArrayEquals(p.toCharArray(),BackupPassword.resolve(p,""));
        }
    }

    @Test public void restoreOnNewDeviceWithWrittenKey()throws Exception{
        String recovery=BackupPassword.newKey();
        String written=BackupPassword.formatted(recovery).toLowerCase(Locale.ROOT);
        assertEquals(32,recovery.length());
        BackupPassword fresh=new BackupPassword(RuntimeEnvironment.getApplication());
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            long id=db.start(10);db.end(id,11);
            ByteArrayOutputStream data=new ByteArrayOutputStream();
            Backup97.save(db,data,BackupPassword.resolve("0781",recovery));
            id=db.start(20);db.end(id,21);
            assertThrows(Exception.class,()->Backup97.restore(db,new ByteArrayInputStream(data.toByteArray()),
                    fresh.unlock("0781",BackupPassword.newKey())));
            assertEquals(2,db.sum("SELECT count(*) FROM trips"),0);
            Backup97.restore(db,new ByteArrayInputStream(data.toByteArray()),fresh.unlock("0781",written));
            assertEquals(1,db.sum("SELECT count(*) FROM trips"),0);
        }
    }

    @Test public void threeEyesAlignAndConfirmationOnlyShowsOwnEntry(){
        try(org.robolectric.android.controller.ActivityController<Activity> controller=
                    Robolectric.buildActivity(Activity.class).setup()){
            Activity a=controller.get();
            DriveUi ui=new DriveUi(a);
            LinearLayout box=ui.column();
            EditText pass=ui.field(box,"NAS","","",129);
            EditText backup=ui.field(box,"Sicherung",BackupPassword.HINT,"",129);
            EditText confirm=ui.field(box,"Wiederholen","","",129);
            SecretField.attach(ui,pass,a.getWindow(),()->"synthetic");
            SecretField.attach(ui,backup,a.getWindow(),()->"synthetic");
            SecretField.entry(ui,confirm,a.getWindow());
            a.setContentView(box);
            box.measure(View.MeasureSpec.makeMeasureSpec(960,View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(0,View.MeasureSpec.UNSPECIFIED));
            assertTrue(pass.getMeasuredWidth()>0);
            assertEquals(pass.getMeasuredWidth(),backup.getMeasuredWidth());
            assertEquals(pass.getMeasuredWidth(),confirm.getMeasuredWidth());
            LinearLayout row=(LinearLayout)confirm.getParent();
            ImageButton eye=(ImageButton)row.getChildAt(2);
            TextView shown=(TextView)row.getChildAt(1);
            eye.performClick();
            assertEquals(0,shown.length());
            confirm.setText("0807");eye.performClick();
            assertEquals("0807",shown.getText().toString());
            assertTrue((a.getWindow().getAttributes().flags&WindowManager.LayoutParams.FLAG_SECURE)!=0);
            ((LinearLayout)backup.getParent()).getChildAt(2).performClick();
            assertEquals(0,shown.length());
            assertEquals("0807",confirm.getText().toString());
        }
    }
}
