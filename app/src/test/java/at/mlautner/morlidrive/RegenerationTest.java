package at.mlautner.morlidrive;

import java.util.Map;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;
import static at.mlautner.morlidrive.Regeneration.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class RegenerationTest {
    private static final String ON="01030000000000AAAAAAAA", OFF="01020000000000";
    private static ObdClient.Snapshot frame(long time,String value){
        return new ObdClient.Snapshot(Map.of(),Map.of(139,time),"",Map.of(139,value));
    }

    @Test public void onlyReportedSignalsCount(){
        assertEquals(ACTIVE,state(ON,DPF));
        assertEquals(UNSUPPORTED,state(ON,NOX));
        assertEquals(INACTIVE,state(OFF,DPF));
        assertEquals(ACTIVE,state("05040000000000",NOX));
        assertEquals(INACTIVE,state("05040000000000",DPF));
        assertEquals(UNSUPPORTED,state("08080000000000",NOX));
        assertEquals(UNKNOWN,state("0103",DPF));
        assertEquals(UNKNOWN,state("01030000000000 / 01000000000000",DPF));
        assertEquals(UNKNOWN,state(null,NOX));
    }

    @Test public void transitionsAndGaps(){
        Channel dpf=new Channel("DPF",DPF);
        assertFalse(dpf.accept(OFF,1000,1000));
        assertFalse(dpf.accept(ON,3000,3000));
        assertTrue(dpf.observedStart);
        assertTrue(dpf.banner(4000).contains("00:01"));
        assertFalse(dpf.accept(OFF,3000,3000));
        assertTrue(dpf.accept(OFF,8000,8000));
        assertTrue(dpf.summary.contains("00:05 min"));
        String lastConfirmed=dpf.summary;
        assertTrue(dpf.banner(9000).contains("beendet"));
        assertFalse(dpf.accept(OFF,10000,10000));
        assertEquals("",dpf.banner(30000));
        assertFalse(dpf.accept(ON,31000,31000));
        assertTrue(dpf.detail(31000).contains("Beobachtet ab"));
        assertEquals("",dpf.banner(40000));
        assertFalse(dpf.accept(OFF,43000,43000));
        assertEquals("",dpf.banner(43000));
        assertEquals(lastConfirmed,dpf.summary);
        assertTrue(dpf.detail(43000).contains(lastConfirmed));
    }

    @Test public void confirmedEndsStayWithProfileAndRespectRecording(){
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            Regeneration r=new Regeneration();
            db.set("record_sensors","1");
            r.collect(db,1,1000,frame(1000,ON));
            assertTrue(r.banner(1,1000).contains("DPF"));
            assertTrue(r.details(1,1000).contains("NOₓ-Kat · Status nicht gemeldet"));
            r.collect(db,1,2000,null);
            assertEquals("",r.banner(1,2000));
            r.collect(db,1,3000,frame(3000,OFF));
            assertEquals("",db.get("regen_dpf_1",""));
            r.collect(db,1,4000,frame(4000,ON));
            r.collect(db,1,9000,frame(9000,OFF));
            assertTrue(db.get("regen_dpf_1","").contains("00:05 min"));
            r.collect(db,2,10000,null);
            assertEquals("",r.details(2,10000));
            assertEquals("",r.banner(1,10000));
            db.set("record_sensors","0");
            r.collect(db,2,12000,frame(12000,ON));
            r.collect(db,2,15000,frame(15000,OFF));
            assertEquals("",db.get("regen_dpf_2",""));
            r.collect(db,1,17000,null);
            assertTrue(r.details(1,17000).contains("00:05 min"));
        }
    }
}
