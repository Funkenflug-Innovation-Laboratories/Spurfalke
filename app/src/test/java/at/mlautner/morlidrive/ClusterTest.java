package at.mlautner.morlidrive;

import android.os.SystemClock;
import java.io.IOException;
import java.util.*;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class ClusterTest {
    @Test public void acceptsOnlyCompleteFramesWithMatchingLengths(){
        assertEquals(80,ObdCodec.decode("7E8 03 41 2F CC AA AA AA AA",47),.01);
        assertEquals(90,ObdCodec.decode("18DAF110 8 03 41 5C 82 00 00 00 00",92),0);
        assertEquals(90,ObdCodec.decode("7E8 08 03 41 5C 82 AA AA AA AA",92),0);
        assertTrue(Double.isNaN(ObdCodec.decode("7E8 04 41 5C 82 AA AA AA AA",92)));
        assertTrue(Double.isNaN(ObdCodec.decode("7E8 03 41 5C 82 AA",92)));
        assertTrue(Double.isNaN(ObdCodec.decode("41 2F CC AA",47)));
    }

    @Test public void briefMissKeepsOriginalTimeAndQuicklyRetries(){
        ObdClient.Readings r=new ObdClient.Readings();
        for(int p:new int[]{47,92}){
            assertTrue(r.accept(p,p==47?"412F00":"415C82",1000));
            assertFalse(r.accept(p,"NO DATA",2000));
            assertEquals(1000L,(long)r.times.get(p));
            assertTrue(r.retryAfter.get(p)<5000L);
            assertFalse(r.accept(p,p==47?"412F0000":"415C0000",5000));
            assertTrue(r.hasRecent(p,16000));
            assertFalse(r.hasRecent(p,16001));
            assertFalse(r.accept(p,"NO DATA",17000));
            assertFalse(r.values.containsKey(p));
            assertFalse(r.raw.containsKey(p));
            assertEquals(47000L,(long)r.retryAfter.get(p));
            assertTrue(r.accept(p,p==47?"412FCC":"415C80",48000));
            assertFalse(r.retryAfter.containsKey(p));
        }
        assertTrue(r.accept(13,"410D12",10));
        assertFalse(r.accept(13,"NO DATA",11));
        assertFalse(r.values.containsKey(13));
    }

    private final List<String> sent=new ArrayList<>();
    private String reply(String cmd){
        sent.add(cmd);
        switch(cmd){
            case "ATDPN": return "A6\r";
            case "222206":return "77E 04 62 22 06 16 AA AA AA";
            case "22202F":return "22202F\r62202F68";
            default:return "OK\r";
        }
    }
    @Test public void missingStandardReadingsCanUseVwDisplayWithoutInventingPids()throws Exception{
        long now=SystemClock.elapsedRealtime();
        VwCluster c=new VwCluster(1,50);
        c.poll(this::reply,now,false,false);
        assertTrue(sent.isEmpty());
        c.poll(this::reply,now,true,true);
        assertEquals(Arrays.asList("ATDPN","ATSH714","ATCRA77E","222206","22202F","ATSH7DF","ATCRA"),sent);
        ObdClient.Snapshot data=new ObdClient.Snapshot(Map.of(5,88d),Map.of(5,now),"",Map.of(),c);
        assertEquals(44,data.display(47),0);
        assertEquals(46,data.display(92),0);
        assertTrue(Double.isNaN(data.get(47)));
        assertTrue(Double.isNaN(data.get(92)));
        assertEquals("44 % · VW",ObdClient.tankLabel(data));
        assertTrue(Comfort.warmth(data).contains("Öl 46°"));
        assertFalse(data.raw.containsKey(47));
        assertTrue(Double.isNaN(Telemetry.sample(data,now)[4]));
        data=new ObdClient.Snapshot(Map.of(47,0d,92,95d),Map.of(47,now,92,now),"",Map.of(),c);
        assertEquals("0 %",ObdClient.tankLabel(data));
        assertEquals(95,data.display(92),0);
        assertNull(data.alternative(92));
        sent.clear();
        c.poll(this::reply,now+2000,true,true);
        assertTrue(sent.isEmpty());
        c.poll(this::reply,now+4500,true,true);
        assertFalse(sent.contains("222206"));
        assertTrue(sent.contains("22202F"));
        assertFalse(c.tank.fresh(now+15001));
        c.reconnect();
        assertNull(c.oil);
        assertNull(c.tank);
    }

    @Test public void noWrongModuleSentinelsOrAssumedCapacity()throws Exception{
        assertEquals(-1,VwCluster.readByte("7E8 04 62 22 06 16","2206"));
        assertEquals(-1,VwCluster.readByte("77E 04 62 20 2F 16","2206"));
        assertEquals(-1,VwCluster.readByte("7F2231","2206"));
        VwCluster c=new VwCluster(1,0);
        c.poll(this::reply,0,true,true);
        assertFalse(sent.contains("222206"));
        assertNull(c.tank);
        assertNotNull(c.oil);
        c=new VwCluster(1,50);
        c.poll(cmd->cmd.equals("222206")?"6222063F":cmd.equals("22202F")?"62202FFF":reply(cmd),0,true,true);
        assertNull(c.oil);
        assertNull(c.tank);
    }

    @Test public void protocolAndAddressFailuresDoNotLeakIntoStandardPolling()throws Exception{
        VwCluster c=new VwCluster(1,50);
        c.poll(cmd->{sent.add(cmd);return "A7";},0,true,true);
        assertEquals(List.of("ATDPN"),sent);
        c.reconnect();
        sent.clear();
        c.poll(cmd->cmd.equals("ATCRA77E")?"?":reply(cmd),1,true,true);
        assertEquals(List.of("ATDPN","ATSH714","ATSH7DF"),sent);
        c.reconnect();
        sent.clear();
        assertThrows(IOException.class,()->c.poll(cmd->{
            if(cmd.equals("222206"))throw new IOException();
            return reply(cmd);
        },2,true,true));
        assertEquals(List.of("ATSH7DF","ATCRA"),sent.subList(sent.size()-2,sent.size()));
        c.reconnect();
        assertThrows(IOException.class,()->c.poll(cmd->cmd.equals("ATSH7DF")?"?":reply(cmd),3,true,true));
    }

    @Test public void manualStartAfterDrivingIsNotPresentedAsCurrentFuel(){
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.set(Cockpit97.key(db,"tank"),"50");
            db.set(Cockpit97.key(db,"startPercent"),"100");
            db.set(Cockpit97.key(db,"startKm"),"-250");
            Cockpit97 cockpit=new Cockpit97(db);
            assertEquals("Start 100 % · Ø fehlt",cockpit.fuel(null));
            db.set(Cockpit97.key(db,"consumption"),"5");
            cockpit.recalc();
            assertEquals("≈ 75 %",cockpit.fuel(null));
            long now=SystemClock.elapsedRealtime();
            ObdClient.Snapshot water=new ObdClient.Snapshot(Map.of(5,90d),Map.of(5,now));
            assertEquals("–",cockpit.value(11,water));
            assertTrue(Comfort.warmth(water).contains("Öl –"));
        }
    }
}
