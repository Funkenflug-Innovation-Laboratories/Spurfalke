package at.mlautner.morlidrive;

import java.io.StringWriter;
import java.util.Arrays;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class LegacyLambdaTest {
    private Store golf(){
        Store db=new Store(RuntimeEnvironment.getApplication());
        db.set(Cockpit97.key(db,"model"),"golf7-variant");
        FuelArchive.select(db,FuelArchive.PLUS);
        return db;
    }

    private long record(Store db,long start,boolean old,int peak){
        long id=db.start(start);
        for(int i=0;i<=30;i++){
            int raw=i<2?peak:3072;
            long time=start+i*1000L;
            TripEngine.Fix f=new TripEngine.Fix(time,time,Math.toDegrees(i*10.0/6371000),0,36,5);
            f.sensors=new double[Telemetry.PIDS.length];
            Arrays.fill(f.sensors,Double.NaN);
            for(int j=0;j<Telemetry.PIDS.length;j++){
                if(Telemetry.PIDS[j]==16)f.sensors[j]=18.096;
                if(Telemetry.PIDS[j]==36)f.sensors[j]=old?raw/32768.0:raw*32.0/65535;
            }
            db.point(id,f,i*10);
        }
        db.end(id,start+30000);
        return id;
    }

    @Test public void onlyWithLaterReferenceAndNoMutation()throws Exception{
        try(Store db=golf()){
            long early=record(db,1,true,20479);
            assertEquals(0,ObdFuel.scan(db,"1",FuelArchive.DIESEL).accepted);
            assertFalse(LegacyLambda.recover(db,"1",""+early));
            long reference=record(db,50000,false,20479);
            long after=record(db,90000,true,20479);
            ObdFuel all=ObdFuel.scan(db,"1",FuelArchive.DIESEL);
            assertEquals(2,all.accepted);
            assertEquals(1,all.recoveredTrips);
            assertEquals(300,all.recoveredMeters,.01);
            assertEquals(all.rate(reference),all.rate(early),1e-8);
            assertTrue(Double.isNaN(all.rate(after)));
            assertFalse(LegacyLambda.recover(db,"1",""+after));
            assertFalse(LegacyLambda.recover(db,"1",""+reference));
            StringWriter out=new StringWriter();
            SensorReport.Summary report=SensorReport.summarize(db,"1",""+early,out);
            assertTrue(report.recovered);
            assertTrue(out.toString().contains("0,624969482421875;"));
            assertTrue(out.toString().contains("9,999664301518273"));
            assertTrue(out.toString().contains("nachgerechnet"));
            assertEquals(20479/32768.0,db.sum("SELECT MAX(pid_36) FROM samples JOIN points ON points.id=samples.point WHERE trip="+early),0);
            assertEquals(all.average(),ObdFuel.scan(db,"1",FuelArchive.DIESEL).average(),0);
            FuelArchive.select(db,FuelArchive.S95);
            assertFalse(LegacyLambda.recover(db,"1",""+early));
            assertEquals(0,ObdFuel.scan(db,"1",FuelArchive.PETROL).recoveredTrips);
        }
    }

    @Test public void rejectMixedGridsAndMissingPlateau(){
        try(Store db=golf()){
            long mixed=record(db,1,true,20479);
            db.getWritableDatabase().execSQL("UPDATE samples SET pid_36=0.1051 WHERE point=(SELECT MAX(point) FROM samples)");
            long ambiguous=record(db,40000,true,20478);
            record(db,80000,false,20479);
            assertEquals(LegacyLambda.UNKNOWN,LegacyLambda.scale(db,mixed));
            assertEquals(LegacyLambda.UNKNOWN,LegacyLambda.scale(db,ambiguous));
            assertEquals(0,ObdFuel.scan(db,"1",FuelArchive.DIESEL).recoveredTrips);
        }
    }

    @Test public void neverUseEvidenceFromAnotherCar(){
        try(Store db=golf()){
            long early=record(db,1,true,20479);
            db.selectVehicle(db.addVehicle("Zweitwagen","XX"));
            record(db,50000,false,20479);
            db.selectVehicle(1);
            assertFalse(LegacyLambda.recover(db,"1",""+early));
            assertEquals(0,ObdFuel.scan(db,"1",FuelArchive.DIESEL).recoveredTrips);
        }
    }
}
