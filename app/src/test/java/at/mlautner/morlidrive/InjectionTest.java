package at.mlautner.morlidrive;

import android.database.sqlite.SQLiteDatabase;
import android.os.SystemClock;
import java.io.*;
import java.util.*;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class InjectionTest {
    @Test public void profileAndFourStrokeUnits(){
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.set(Cockpit97.key(db,"model"),"golf7-variant");
            FuelArchive.select(db,FuelArchive.S95);
            assertFalse(VwCluster.golfTdi(db));
            FuelArchive.select(db,FuelArchive.PLUS);
            assertTrue(VwCluster.golfTdi(db));
            db.selectVehicle(db.addVehicle("Zweitwagen","XX"));
            assertFalse(VwCluster.golfTdi(db));
        }
        assertEquals(3.6,ObdFuel.fromInjection(12.48,2000),.000001);
        assertEquals(0,ObdFuel.fromInjection(0,2000),0);
        assertTrue(Double.isNaN(ObdFuel.fromInjection(-1,2000)));
        assertTrue(Double.isNaN(ObdFuel.fromInjection(5,0)));
        assertTrue(Double.isNaN(ObdFuel.fromInjection(200,1500)));
    }

    @Test public void standardNeedsRecentRpmAndMatchingDieselProfile(){
        assertTrue(ObdClient.pollPid(0xA2,Set.of(12),false));
        long now=SystemClock.elapsedRealtime();
        ObdClient.Readings r=new ObdClient.Readings();
        assertTrue(r.accept(0xA2,"41 A2 01 90",now));
        assertTrue(r.accept(12,"410C1F40",now));
        assertEquals(12.5,r.values.get(162),0);
        assertTrue(Double.isNaN(r.snapshot("",null).injectionFlow(now)));
        r.golfTdi=true;
        ObdClient.Snapshot data=r.snapshot("",null);
        assertEquals(ObdFuel.fromInjection(12.5,2000),data.injectionFlow(now),.00001);
        assertEquals(3,data.fuelReading().best);
        assertTrue(Double.isNaN(data.injectionFlow(now-1)));
        assertTrue(Double.isNaN(data.injectionFlow(now+3001)));
        r.accept(12,"410C1F40",now+1600);
        assertTrue(Double.isNaN(r.snapshot("",null).injectionFlow(now+1600)));
        assertFalse(r.accept(0xA2,"41A2FFFF",now+1600));
        assertFalse(r.values.containsKey(0xA2));
    }

    @Test public void vwReadRestoresAddressAndKeepsStandardPidSeparate()throws Exception{
        List<String> sent=new ArrayList<>();
        VwCluster.Link link=cmd->{
            sent.add(cmd);
            if(cmd.equals("ATDPN"))return "A6";
            if(cmd.equals("221139"))return "7E8 05 62 11 39 04 E0 AA AA";
            return "OK";
        };
        new VwCluster(1,50,false).pollInjection(link,123);
        assertTrue(sent.isEmpty());
        VwCluster cluster=new VwCluster(1,50,true);
        cluster.pollInjection(link,SystemClock.elapsedRealtime());
        assertEquals(List.of("ATDPN","ATSH7E0","ATCRA7E8","221139","ATSH7DF","ATCRA"),sent);
        long now=cluster.injection.at;
        ObdClient.Snapshot sample=new ObdClient.Snapshot(Map.of(12,2000d),Map.of(12,now),"",Map.of(),cluster);
        assertEquals(12.48,sample.display(162),.0001);
        assertTrue(Double.isNaN(sample.sampleAt(162,now)));
        assertEquals(3.6,sample.injectionFlow(now),.00001);
        assertTrue(Double.isNaN(sample.vwAt(now-1)));
        assertTrue(Double.isNaN(sample.vwAt(now+3001)));
        cluster.reconnect();
        sent.clear();
        cluster.pollInjection(cmd->cmd.equals("221139")?"7F2231":link.send(cmd),now+1000);
        assertNull(cluster.injection);
        int size=sent.size();
        cluster.pollInjection(link,now+100000);
        assertEquals(size,sent.size());
        cluster.reconnect();
        assertThrows(IOException.class,()->cluster.pollInjection(cmd->{
            if(cmd.equals("221139"))throw new IOException();
            return link.send(cmd);
        },now+110000));
        assertEquals(List.of("ATSH7DF","ATCRA"),sent.subList(sent.size()-2,sent.size()));
    }

    @Test public void sameSectionsCompareWithoutReplacingActualFuelAndPersist()throws Exception{
        assertEquals(0,new ObdFuel.Reading(0,4,5,3).selected(),0);
        assertEquals(4,new ObdFuel.Reading(Double.NaN,4,5,3).selected(),0);
        assertEquals(3,new ObdFuel.Reading(Double.NaN,Double.NaN,5,3).selected(),0);
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            long id=db.start(1);
            for(int i=0;i<=100;i++){
                TripEngine.Fix f=new TripEngine.Fix(i*1000,i*1000,Math.toDegrees(i*10/6371000d),0,36,4);
                f.sensors=new double[Telemetry.PIDS.length];Arrays.fill(f.sensors,Double.NaN);
                for(int j=0;j<Telemetry.PIDS.length;j++){
                    if(Telemetry.PIDS[j]==16)f.sensors[j]=18.096;
                    if(Telemetry.PIDS[j]==36)f.sensors[j]=1.5;
                }
                if(i<=50){f.vwInjection=6.24;f.injectionFlow=ObdFuel.fromInjection(6.24,2000);}
                db.point(id,f,i*10);
            }
            db.end(id,100001);
            ObdFuel o=ObdFuel.scan(db,"1",FuelArchive.DIESEL);
            ObdFuel.Comparison c=o.comparison;
            assertEquals(10,c.rate(2),.001);assertEquals(5,c.rate(3),.001);
            int k=ObdFuel.pair(2,3);
            assertEquals(.5,c.sharedKm[k],.001);
            assertEquals(-5,100*c.delta[k]/c.sharedKm[k],.001);
            assertEquals(0,c.sharedKm[0],0);
            assertEquals(51,c.points[3]);
            StringWriter csv=new StringWriter();
            SensorReport.read(db,"1",""+id,csv);
            assertTrue(csv.toString().contains("VW · Einspritzmenge [mg/Hub]"));
            assertTrue(csv.toString().contains("6,24;1,8"));
            ByteArrayOutputStream data=new ByteArrayOutputStream();
            char[] code="synthetic test".toCharArray();
            Backup97.save(db,data,code);
            db.getWritableDatabase().delete("samples",null,null);
            Backup97.restore(db,new ByteArrayInputStream(data.toByteArray()),code);
            assertEquals(5,ObdFuel.scan(db,"1",FuelArchive.DIESEL).comparison.rate(3),.001);
        }
    }

    @Test public void backupAndUpgradeFromBuild23()throws Exception{
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            SQLiteDatabase sql=db.getWritableDatabase();
            sql.execSQL("DROP TABLE samples");
            sql.execSQL("CREATE TABLE samples(point INTEGER PRIMARY KEY,rpm REAL,coolant REAL,volts REAL,flow REAL,tank REAL,speed REAL)");
            db.onUpgrade(sql,5,7);
            sql.execSQL("INSERT INTO samples(point,rpm,pid_162) VALUES(5,790,4.0)");
            ByteArrayOutputStream data=new ByteArrayOutputStream();
            char[] code="synthetic test".toCharArray();
            Backup97.save(db,data,code);
            db.onUpgrade(sql,7,8);
            assertEquals(790,db.sum("SELECT rpm FROM samples WHERE vw_injection IS NULL"),0);
            sql.delete("samples",null,null);
            Backup97.restore(db,new ByteArrayInputStream(data.toByteArray()),code);
            assertEquals(4,db.sum("SELECT pid_162 FROM samples WHERE injection_lph IS NULL"),0);
        }
    }
}
