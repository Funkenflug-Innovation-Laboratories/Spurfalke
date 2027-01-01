package at.mlautner.morlidrive;

import android.content.*;
import java.io.*;
import java.util.*;
import java.util.zip.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class VoicePackTest {
    Context c;
    SharedPreferences p;
    @Before public void init(){
        c=RuntimeEnvironment.getApplication();p=NavTools.prefs(c);p.edit().clear().commit();
    }
    private byte[] pack()throws Exception{
        VoiceLine v=new VoiceLine();v.text="Probeansage";v.rate=145;v.pitch=67;v.volume=81;
        v.voice="test-voice";v.engine="test.engine";v.automatic=false;
        v.events.clear();v.events.addAll(EnumSet.of(VoiceEvent.RIDE,VoiceEvent.FUEL,VoiceEvent.MISSED));
        VoiceLine.save(c,v,false);
        p.edit().putString(RideTimer.KEY,"CUSTOM").putInt(RideTimer.MIN,7).putInt(RideTimer.MAX,12)
                .putBoolean(VoiceEvent.FUEL.setting(),false).putBoolean(VoiceEvent.MASTER,false)
                .putString("private-route","not-to-export").commit();
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();
        assertEquals(2,VoicePack.write(c,bytes));
        return bytes.toByteArray();
    }
    @Test public void restoresOnlyVoicePreferencesAndKeepsSettings()throws Exception{
        byte[] zip=pack();
        String expected=VoiceLine.read(c).get(1).json().toString();
        p.edit().clear().putBoolean("voice",false).putString("ttsEngine","device.engine").commit();
        assertEquals(2,VoicePack.read(c,new ByteArrayInputStream(zip),true));
        assertEquals(expected,VoiceLine.read(c).get(1).json().toString());
        assertFalse(p.contains("private-route"));assertFalse(p.getBoolean("voice",true));
        assertEquals("device.engine",p.getString("ttsEngine",""));
        assertFalse(p.getBoolean(VoiceEvent.FUEL.setting(),true));
        assertFalse(p.getBoolean(VoiceEvent.MASTER,true));
        assertEquals("CUSTOM",p.getString(RideTimer.KEY,""));
        assertEquals(7,p.getInt(RideTimer.MIN,0));assertEquals(12,p.getInt(RideTimer.MAX,0));
    }
    @Test public void mergeTwiceThenReplace()throws Exception{
        byte[] zip=pack();
        VoiceLine extra=new VoiceLine();extra.text="Behalten";VoiceLine.save(c,extra,false);
        for(int i=0;i<2;i++){
            VoicePack.read(c,new ByteArrayInputStream(zip),false);
            assertEquals(3,VoiceLine.read(c).size());
        }
        VoicePack.read(c,new ByteArrayInputStream(zip),true);assertEquals(2,VoiceLine.read(c).size());
    }
    @Test public void truncatedOrUnexpectedEntryPreservesCurrentLibrary()throws Exception{
        byte[] data=pack();
        ByteArrayOutputStream broken=new ByteArrayOutputStream();
        try(ZipInputStream zip=new ZipInputStream(new ByteArrayInputStream(data));ZipOutputStream out=new ZipOutputStream(broken)){
            zip.getNextEntry();out.putNextEntry(new ZipEntry("spurfalke.json"));
            byte[] buf=new byte[512];
            for(int n;(n=zip.read(buf))!=-1;)out.write(buf,0,n);
            out.closeEntry();out.putNextEntry(new ZipEntry("extra"));out.write(42);out.closeEntry();
        }
        p.edit().putString(RideTimer.KEY,"OFF").commit();
        Map<String,?> snapshot=p.getAll();
        for(byte[] input:new byte[][]{Arrays.copyOf(data,data.length/2),broken.toByteArray()}){
            try{VoicePack.read(c,new ByteArrayInputStream(input),true);fail("invalid package");}catch(IOException expected){}
            assertEquals(snapshot,p.getAll());
        }
    }
}
