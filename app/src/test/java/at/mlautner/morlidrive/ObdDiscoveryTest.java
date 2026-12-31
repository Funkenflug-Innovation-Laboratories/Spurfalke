package at.mlautner.morlidrive;

import android.os.SystemClock;
import java.util.*;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class ObdDiscoveryTest {
    // Synthetic bitmaps for the 24 decoded + 7 raw PIDs seen on the A71.
    private static final String[] GOLF={
        "4100983BA013","4120B801A001","4140CCD20001","416002000301","418000200000"
    };

    @Test public void twoIgnitionCyclesRecoverAllGolfPidsWithoutLosingSpeed(){
        for(String failure:new String[]{"SEARCHING...\rUNABLE TO CONNECT","NO DATA"}){
            ObdClient.Discovery scan=new ObdClient.Discovery();
            assertEquals("0100",scan.command());
            assertFalse(scan.accept(failure,100));
            assertNull(scan.signals(null));
            ObdClient.Readings r=new ObdClient.Readings();
            long now=SystemClock.elapsedRealtime();
            for(String reply:new String[]{"410400","41055A","410B64","410C0FA0","410D00",
                    "410F32","411100","413364","414237E8"}){
                assertTrue(r.accept(Integer.parseInt(reply.substring(2,4),16),reply,now));
            }
            assertEquals(9,r.values.size());
            assertFalse(scan.due(2099));
            Set<Integer> known=null;
            for(int i=0;i<GOLF.length;i++){
                long at=2100+i*500;
                assertTrue(scan.due(at));
                assertEquals(String.format(Locale.ROOT,"01%02X",32*i),scan.command());
                assertTrue(scan.accept(GOLF[i],at));
                known=scan.signals(known==null?r.raw.keySet():known);
                r.configure(known);
                assertEquals(Long.valueOf(now),r.times.get(13));
                assertEquals(0,r.values.get(13),0);
            }
            assertEquals(31,known.size());
            assertTrue(known.containsAll(Set.of(1,0x10,0x24,0x4F,0x8B)));
            assertFalse(scan.due(Long.MAX_VALUE));
            Set<Integer> poll=new LinkedHashSet<>();
            int cursor=0;
            for(int i=0;i<11;i++)cursor=LiveData.extend(poll,known,cursor);
            assertEquals(known,poll);
            assertTrue(r.accept(0x4F,"414F20000000",now));
            assertTrue(r.accept(1,"410100080000",now));
            assertTrue(r.accept(0x10,"411003E8",now));
            assertTrue(r.accept(0x24,"412420008000",now));
            assertTrue(r.accept(0x8B,"418B0100",now));
            ObdClient.Snapshot data=r.snapshot("",null);
            assertTrue(data.estimatedFlow());
            assertTrue(data.fresh(0x8B));
            assertEquals(1000,data.get(12),0);
        }
    }

    @Test public void partialResponseRetriesOnlyTheMissingPageAndKeepsProbedPids(){
        ObdClient.Discovery scan=new ObdClient.Discovery();
        assertTrue(scan.accept(GOLF[0],0));
        Set<Integer> first=scan.signals(Set.of(0x5E));
        assertFalse(scan.accept("412080",1));
        assertTrue(first.contains(0x0C));
        assertFalse(first.contains(0x20));
        assertFalse(scan.due(2000));
        assertTrue(scan.due(2001));
        assertEquals("0120",scan.command());
        assertTrue(scan.accept(GOLF[1],2001));
        assertFalse(first.contains(0x24));
        assertTrue(scan.signals(first).containsAll(Set.of(0x0C,0x24,0x5E)));
        assertEquals("0140",scan.command());
        assertTrue(scan.accept("414000000000",2002));
        assertFalse(scan.due(Long.MAX_VALUE));
    }

    @Test public void repeatedFailuresBackOffAndResetAfterProgress(){
        ObdClient.Discovery scan=new ObdClient.Discovery();
        long now=0;
        for(int delay:new int[]{2,4,8,16,16}){
            assertFalse(scan.accept("410000000000",now));
            now+=delay*1000;
            assertFalse(scan.due(now-1));
            assertTrue(scan.due(now));
        }
        assertTrue(scan.accept(GOLF[0],now));
        assertFalse(scan.accept("NO DATA",now));
        assertTrue(scan.due(now+2000));
        assertTrue(scan.accept("412080000000",now+2000));
        assertFalse(scan.due(Long.MAX_VALUE));
    }

    @Test public void lateScaleDiscoveryDiscardsOnlyAffectedReadings(){
        ObdClient.Readings r=new ObdClient.Readings();
        r.accept(0x10,"411003E8",10);
        r.accept(0x0B,"410BFF",10);
        r.accept(0x24,"41247D008000",10);
        r.accept(0x50,"415064000000",11);
        r.accept(0x10,"4110E290",12);
        r.accept(0x4F,"NO DATA",12);
        r.configure(Set.of(0x4F,0x50));
        assertFalse(r.values.containsKey(0x0B));
        assertFalse(r.values.containsKey(0x24));
        assertTrue(r.due(0x4F,13));
        assertEquals(885.02,r.values.get(0x10),.01);
        r.accept(0x10,"4110E290",14);
        assertEquals(885.02,r.values.get(0x10),.01);
    }
}
