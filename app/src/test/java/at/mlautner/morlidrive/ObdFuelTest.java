package at.mlautner.morlidrive;

import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import org.json.*;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class ObdFuelTest {
    private static TripEngine.Fix fix(int sec,double meters,boolean moving){
        return new TripEngine.Fix(sec*1000L,sec*1000L,Math.toDegrees(meters/6371000),0,moving?36:0,5);
    }
    private static ObdFuel.Trip drive(int seconds,double flow,int source){
        ObdFuel.Trip t=new ObdFuel.Trip(seconds*10);
        for(int i=0;i<=seconds;i++)t.accept(fix(i,i*10,true),flow,source);
        return t;
    }
    @Test public void distanceWeightAndTripCosts()throws Exception{
        ObdFuel o=new ObdFuel();
        o.finish(1,drive(100,3.6,1));
        assertEquals(10,o.average(),.00001);
        o.finish(2,drive(400,1.8,2));
        assertEquals(6,o.average(),.00001);
        assertTrue(o.estimated);
        CarCosts c=new CarCosts(new JSONObject().put("litrePrice",2),0,7,0,
                new FuelPrices(new JSONArray(),null,0),o);
        assertTrue(c.useObd);
        assertEquals(6,c.litres100,.001);
        assertEquals(.2,c.amount(1,1),.0001);
        assertEquals(.4,c.amount(2,4),.0001);
        assertEquals(.12,c.amount(0,1),.0001);
        o.finish(3,drive(500,Double.NaN,1));
        c=new CarCosts(new JSONObject().put("litrePrice",2),0,7,0,
                new FuelPrices(new JSONArray(),null,0),o);
        assertTrue(c.useObd);
        assertEquals(6,c.litres100,.001);
        assertEquals(.12,c.amount(3,1),.0001);
        assertEquals(c.total*10,c.amount(1,1)+c.amount(2,4)+c.amount(3,5),.0001);
    }
    @Test public void parallelSourcesAndCommonDistance()throws Exception{
        ObdFuel.Trip trip=new ObdFuel.Trip(1000);
        for(int i=0;i<=100;i++){
            trip.accept(fix(i,i*10,true),new ObdFuel.Reading(3.6,i<=50?1.8:Double.NaN,.9));
        }
        assertEquals(10,trip.rate(),.0001);
        ObdFuel.Comparison c=trip.comparison;
        assertEquals(10,c.rate(0),.0001);assertEquals(5,c.rate(1),.0001);assertEquals(2.5,c.rate(2),.0001);
        assertEquals(.5,c.sharedKm[0],.0001);assertEquals(1,c.sharedKm[1],.0001);
        assertEquals(-5,100*c.delta[0]/c.sharedKm[0],.0001);
        assertEquals(-2.5,100*c.delta[2]/c.sharedKm[2],.0001);
        assertEquals(0,new ObdFuel.Reading(0,1,2).selected(),0);
        assertEquals(1,new ObdFuel.Reading(80,1,2).selected(),0);
        assertEquals(2,new ObdFuel.Reading(-1,Double.NaN,2).selected(),0);
        assertEquals(3.6,ObdFuel.fromMass(.832,4),.0001);
        ObdFuel o=new ObdFuel();o.finish(2,trip);
        JSONArray book=new JSONArray("[{odo:0,full:1,liters:1,total:2},{odo:100,full:1,liters:6,total:12}]");
        CarCosts costs=new CarCosts(new JSONObject(),0,7.5,0,new FuelPrices(book,null,0),o);
        assertEquals(10,costs.litres100,.0001);
        assertEquals(6,costs.bookRate,.001);
        assertEquals(7.5,costs.manualRate,.001);
    }
    @Test public void allTripsAndObdSurviveBackupAndRestore()throws Exception{
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            long first=db.start(1);
            ObdFuel.Live live=new ObdFuel.Live();live.start(db);
            for(int i=0;i<=100;i++){
                TripEngine.Fix f=fix(i,10*i,true);
                f.sensors=new double[Telemetry.PIDS.length];
                java.util.Arrays.fill(f.sensors,Double.NaN);
                for(int j=0;j<Telemetry.PIDS.length;j++){
                    switch(Telemetry.PIDS[j]){
                        case 94:f.sensors[j]=3.6;break;
                        case 157:f.sensors[j]=.416;break;
                        case 16:f.sensors[j]=18.096;break;
                        case 36:f.sensors[j]=1.5;break;
                        case 81:f.sensors[j]=4;break;
                    }
                }
                live.add(f,10*i);
                db.point(first,f,10*i);
            }
            assertEquals(10,live.rate("1"),.001);
            assertTrue(Double.isNaN(live.rate("2")));
            live.clear();assertTrue(Double.isNaN(live.rate("1")));
            db.end(first,100000);
            for(int i=1;i<=110;i++){
                long id=db.start(i*200000L);
                db.point(id,fix(i*200+1,0,true),500);
                db.end(id,i*200000L+50000);
            }
            ObdFuel all=ObdFuel.scan(db,"1",0);
            assertEquals(111,all.trips.size());
            assertEquals(56000,all.totalMeters,.01);
            assertEquals(10,all.average(),.001);
            java.io.ByteArrayOutputStream data=new java.io.ByteArrayOutputStream();
            char[] password=BackupPassword.resolve("0492",BackupPassword.newKey());
            Backup97.save(db,data,password);
            db.getWritableDatabase().delete("samples",null,null);
            Backup97.restore(db,new java.io.ByteArrayInputStream(data.toByteArray()),password);
            ObdFuel restored=ObdFuel.scan(db,"1",0);
            assertEquals(111,restored.trips.size());
            assertEquals(10,restored.average(),.001);
            assertEquals(5,restored.comparison.rate(1),.001);
            assertEquals(10,restored.comparison.rate(2),.001);
            SensorReport.Summary report=SensorReport.summarize(db,"1",Long.toString(first),null);
            assertEquals(101,report.withData);
            assertEquals(3.6,report.stats[3].max,.0001);
            TripTrail trace=new TripTrail();
            trace.resume(db,first,110000,120000);
            assertEquals(101,trace.size());
            assertFalse(trace.startsSegment(100));
        }
    }
    @Test public void idleCountsButMissingSamplesNeverBecomeZero(){
        ObdFuel.Trip idle=drive(100,3.6,1);
        for(int i=101;i<=110;i++)idle.accept(fix(i,1000,false),3.6,1);
        assertEquals(11,idle.rate(),.0001);
        // First interval transitions from driving to stopped. Nine have two stationary ends.
        assertEquals(.009,idle.idleLitres,.00001);
        ObdFuel.Trip gaps=drive(100,3.6,1);
        gaps.accept(fix(200,2000,true),3.6,1);
        gaps.accept(fix(201,2010,true),Double.NaN,1);
        gaps.accept(fix(202,2020,true),3.6,1);
        assertFalse(gaps.usable());
        assertEquals(.1,gaps.litres,.00001);
        assertEquals(1000,gaps.matched,.01);
    }
    @Test public void actualDatabaseSeparatesCarsAndIgnoresClippedLambda()throws Exception{
        assertTrue(Double.isNaN(ObdFuel.fromAir(22,31.999,4)));
        assertTrue(Double.isNaN(ObdFuel.fromAir(22,1.9999,4)));
        assertTrue(Double.isNaN(ObdFuel.fromAir(22,1,0)));
        assertTrue(ObdFuel.fromAir(22,3,4)>0);
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            long trip=db.start(1);
            for(int i=0;i<=100;i++){
                TripEngine.Fix f=fix(i,10*i,true);
                f.sensors=new double[Telemetry.PIDS.length];
                java.util.Arrays.fill(f.sensors,Double.NaN);
                for(int j=0;j<Telemetry.PIDS.length;j++){
                    if(Telemetry.PIDS[j]==16)f.sensors[j]=18.096;
                    if(Telemetry.PIDS[j]==36)f.sensors[j]=1.5;
                }
                db.point(trip,f,10*i);
            }
            assertEquals(0,ObdFuel.scan(db,"1",1).trips.size());
            db.end(trip,100000);
            ObdFuel result=ObdFuel.scan(db,"1",1);
            assertEquals(101,result.air);
            assertEquals(0,result.direct);
            assertEquals(10*18.096/(.832*14.5*1.5),result.rate(trip),.001);
            assertEquals(0,ObdFuel.scan(db,"2",1).trips.size());
            assertEquals(0,ObdFuel.scan(db,"1",0).matched,.01);
            assertTrue(Double.isNaN(CarCosts.read(db).litres100));
        }
    }
}
