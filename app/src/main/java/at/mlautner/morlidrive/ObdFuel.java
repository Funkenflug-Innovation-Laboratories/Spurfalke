package at.mlautner.morlidrive;

import android.database.Cursor;
import android.view.View;
import java.util.*;

/** Fuel integral over adjacent stored samples of one trip. No gap is treated as zero flow. */
final class ObdFuel {
    static final String[] SOURCES={"Direkt","Kraftstoffmasse","Luftmasse + Lambda","Einspritzmenge + Drehzahl"};
    static final int COUNT=SOURCES.length,PAIRS=COUNT*(COUNT-1)/2;
    static int pair(int first,int second){return second*(second-1)/2+first;}
    static int type(int family){return family==FuelArchive.DIESEL?4:family==FuelArchive.PETROL?1:0;}
    static double valid(double flow){return flow>=0 && flow<=60?flow:Double.NaN;}
    static double fromMass(double grams,int type){
        return type==4 || type==1?valid(grams*3600/(type==4?832:745)):Double.NaN;
    }
    // Four-cylinder four-stroke Golf TDI. mg per cylinder cycle, two crank revolutions per cycle.
    static double fromInjection(double mg,double rpm){
        if(!(mg>=0 && mg<=150 && rpm>0 && rpm<=6000))return Double.NaN;
        return valid(mg*rpm*4*60/(2*1000*832));
    }
    /** Independent fuel rates in l/h. Zero is a valid measurement. */
    static final class Reading {
        final double[] flow;
        final int best;
        Reading(double direct,double mass,double air){
            this(direct,mass,air,Double.NaN);
        }
        Reading(double direct,double mass,double air,double injection){
            flow=new double[]{valid(direct),valid(mass),valid(air),valid(injection)};
            best=flow[0]>=0?0:flow[1]>=0?1:flow[3]>=0?3:flow[2]>=0?2:-1;
        }
        double selected(){return best<0?Double.NaN:flow[best];}
        static Reading recorded(double direct,double grams,double air,double front,double other,int type,double injection){
            double estimate=fromAir(air,front,type);
            if(!Double.isFinite(estimate))estimate=fromAir(air,other,type);
            return new Reading(direct,fromMass(grams,type),estimate,injection);
        }
        static double sensor(TripEngine.Fix fix,int pid){
            if(fix.sensors!=null)for(int i=0;i<Telemetry.PIDS.length && i<fix.sensors.length;i++)
                if(Telemetry.PIDS[i]==pid)return fix.sensors[i];
            return Double.NaN;
        }
        static Reading recorded(TripEngine.Fix fix,int fallback){
            double type=sensor(fix,81);
            return recorded(sensor(fix,94),sensor(fix,157),sensor(fix,16),sensor(fix,36),sensor(fix,52),
                    Double.isFinite(type)?(int)type:fallback,fix.injectionFlow);
        }
    }
    /** Main thread only, updated on each GPS fix, including the trip start buffer. */
    static final class Live {
        private String vehicle="";
        private Trip trip;
        private int type;
        void start(Store db){
            vehicle=db.vehicleArg();
            type=type(FuelArchive.family(FuelArchive.selection(db)));
            trip=new Trip(0);
        }
        void add(TripEngine.Fix fix,double meters){
            if(trip==null)return;
            trip.meters=meters;
            trip.accept(fix,Reading.recorded(fix,type));
        }
        void clear(){trip=null;vehicle="";}
        double rate(String current){
            return trip!=null && vehicle.equals(current) && trip.usable()?trip.rate():Double.NaN;
        }
    }
    static final class Comparison {
        final double[] km=new double[COUNT],litres=new double[COUNT],sharedKm=new double[PAIRS],delta=new double[PAIRS];
        final long[] points=new long[COUNT];
        void add(Comparison c){
            for(int i=0;i<COUNT;i++){
                km[i]+=c.km[i];litres[i]+=c.litres[i];points[i]+=c.points[i];
            }
            for(int i=0;i<PAIRS;i++){
                sharedKm[i]+=c.sharedKm[i];delta[i]+=c.delta[i];
            }
        }
        void interval(Reading before,Reading after,double seconds,double meters){
            for(int i=0;i<COUNT;i++){
                double sum=before.flow[i]+after.flow[i];
                if(!Double.isFinite(sum))continue;
                km[i]+=meters/1000;
                litres[i]+=sum*seconds/7200;
                // Compare pairs only on exactly the same GPS intervals.
                for(int j=i+1;j<COUNT;j++){
                    double other=before.flow[j]+after.flow[j];
                    if(!Double.isFinite(other))continue;
                    int k=pair(i,j);
                    sharedKm[k]+=meters/1000;
                    delta[k]+=(other-sum)*seconds/7200;
                }
            }
        }
        double rate(int i){return km[i]>=.25?100*litres[i]/km[i]:Double.NaN;}
    }
    static final class Trip {
        double meters;
        long ended;
        final Comparison comparison=new Comparison();
        double matched,litres,idleLitres,observedSeconds,movingSeconds;
        int points,direct,mass,air,injection,withObd,airSamples,lambdaSamples;
        LegacyLambda scale=LegacyLambda.UNKNOWN;
        boolean recovered;
        TripEngine.Fix previous;
        Reading last;
        Trip(double meters){this.meters=meters;}
        void accept(TripEngine.Fix f,double flow,int source){
            accept(f,new Reading(source==1?flow:Double.NaN,source==2?flow:Double.NaN,source==3?flow:Double.NaN));
        }
        void accept(TripEngine.Fix f,Reading reading){
            points++;
            double flow=reading.selected();
            for(int i=0;i<COUNT;i++)if(reading.flow[i]>=0)comparison.points[i]++;
            if(reading.best==0)direct++;
            if(reading.best==1)mass++;
            if(reading.best==2)air++;
            if(reading.best==3)injection++;
            if(previous!=null){
                double lastFlow=last.selected();
                double dt=(f.wall-previous.wall)/1000d;
                boolean moving=f.kmh>=3;
                if(dt>0 && moving)movingSeconds+=dt;
                if(dt>0 && dt<=5 && Double.isFinite(lastFlow) && Double.isFinite(flow)){
                    double distance=TripEngine.meters(previous,f);
                    if(distance<=Math.max(35,85*dt)){
                        comparison.interval(last,reading,dt,moving && distance>=2?distance:0);
                        if(moving){
                            if(distance>=2)matched+=distance;
                            observedSeconds+=dt;
                        }
                        double volume=(lastFlow+flow)*.5*dt/3600;
                        litres+=volume;
                        if(!moving && previous.kmh<3)idleLitres+=volume;
                    }
                }
            }
            previous=f;
            last=reading;
        }
        double rate(){return matched>0?litres*100000/matched:Double.NaN;}
        boolean usable(){
            return Math.round(matched)>=250 && meters>0 && matched+.001>=meters*.80 && matched<=meters*1.10
                    && movingSeconds>0 && observedSeconds>=movingSeconds*.80 && rate()>0 && rate()<=100;
        }
        String exclusion(){
            if(usable())return "";
            if(points==0)return "Keine GPS-Punkte";
            if(withObd==0 && direct+mass+air+injection==0)return "Keine OBD-Messpunkte";
            if(direct+mass+air+injection==0){
                if(airSamples==0 && lambdaSamples==0)return "OBD ohne Durchfluss, Luftmasse oder Lambda";
                if(airSamples==0)return "Luftmasse fehlt";
                if(lambdaSamples==0)return "Lambda fehlt";
                return "Kein gültiges Wertepaar aus Luftmasse und Lambda";
            }
            if(Math.round(matched)<250)return "Weniger als 250 m Messstrecke";
            if(matched+.001<meters*.80 || movingSeconds<=0 || observedSeconds<movingSeconds*.80)
                return "Weniger als 80 % Abdeckung";
            return "Strecke oder Verbrauch unplausibel";
        }
    }
    final Map<Long,Trip> trips=new HashMap<>();
    final Map<String,double[]> excluded=new LinkedHashMap<>();
    final Comparison comparison=new Comparison();
    private String profile="";
    private String signature="";
    private static volatile ObdFuel cached=new ObdFuel();
    double totalMeters,matched,litres,acceptedMeters,acceptedLitres,idle;
    int accepted,direct,mass,air,recoveredTrips;
    double recoveredMeters;
    boolean estimated;
    void finish(long id,Trip t){
        if(t==null)return;
        t.previous=null;t.last=null;
        trips.put(id,t);
        comparison.add(t.comparison);
        totalMeters+=t.meters;
        matched+=t.matched;
        litres+=t.litres;
        direct+=t.direct;mass+=t.mass;air+=t.air;
        if(t.usable()){
            accepted++;
            if(t.recovered && t.air>0){recoveredTrips++;recoveredMeters+=t.matched;}
            acceptedMeters+=t.matched;
            acceptedLitres+=t.litres;
            idle+=t.idleLitres;
            estimated|=t.mass+t.air+t.injection>0;
        }else{
            double[] group=excluded.computeIfAbsent(t.exclusion(),k->new double[2]);
            group[0]++;group[1]+=t.meters;
        }
    }
    double average(){return acceptedMeters>0?acceptedLitres*100000/acceptedMeters:Double.NaN;}
    double rate(long trip){
        Trip one=trips.get(trip);
        return one!=null && one.usable()?one.rate():Double.NaN;
    }
    static double value(Cursor c,int column){return c.isNull(column)?Double.NaN:c.getDouble(column);}
    static double fromAir(double air,double lambda,int fuel){
        if(!(air>0 && air<=200) || fuel!=4 && fuel!=1)return Double.NaN;
        // Old samples do not carry the full scale. Reject both common clipping values.
        if(!(lambda>=(fuel==4?.9:.5) && lambda<31.984) || Math.abs(lambda-2)<.001)return Double.NaN;
        return air*3600/((fuel==4?832:745)*(fuel==4?14.5:14.7)*lambda);
    }
    static ObdFuel scan(Store db,String vehicle,int family){
        ObdFuel result=new ObdFuel();
        boolean golf=family==FuelArchive.DIESEL && vehicle.equals(db.vehicleArg()) && VwCluster.golfTdi(db);
        result.profile=vehicle+"_"+family+"_"+golf;
        ObdFuel old=cached;
        long reference=Long.MIN_VALUE;
        // The points_trip_time index streams each trip in order. Never sort all GPS rows in memory.
        String sql="SELECT id,meters,ended,started FROM trips WHERE vehicle_id=? AND ended IS NOT NULL AND meters>0 ORDER BY started DESC";
        try(Cursor rows=db.getReadableDatabase().rawQuery(sql,new String[]{vehicle})){
            while(rows.moveToNext()){
                long id=rows.getLong(0),ended=rows.getLong(2);
                double meters=rows.getDouble(1);
                Trip trip=result.profile.equals(old.profile)?old.trips.get(id):null;
                if(trip!=null && (trip.ended!=ended || trip.meters!=meters))trip=null;
                LegacyLambda scale=trip!=null?trip.scale:golf?LegacyLambda.scale(db,id):LegacyLambda.UNKNOWN;
                if(scale==LegacyLambda.RANGE_32)reference=Math.max(reference,rows.getLong(3));
                boolean recover=scale==LegacyLambda.STANDARD && ended<reference;
                if(trip==null || trip.recovered!=recover){
                    trip=readTrip(db,id,meters,type(family),recover);
                    trip.scale=scale;
                    trip.ended=ended;
                }
                result.finish(id,trip);
            }
        }
        return result;
    }
    static Trip readTrip(Store db,long id,double meters,int fallback,boolean recover){
        Trip trip=new Trip(meters);
        trip.recovered=recover;
        String sql="SELECT p.time,p.lat,p.lon,p.kmh,s.flow,s.pid_157,s.pid_16,s.pid_36,s.pid_52,s.pid_81,s.injection_lph,s.point "+
                "FROM points p LEFT JOIN samples s ON s.point=p.id WHERE p.trip=? ORDER BY p.time,p.id";
        try(Cursor c=db.getReadableDatabase().rawQuery(sql,new String[]{Long.toString(id)})){
            while(c.moveToNext()){
                long time=c.getLong(0);
                TripEngine.Fix f=new TripEngine.Fix(time,time,c.getDouble(1),c.getDouble(2),c.getDouble(3),1);
                if(!c.isNull(11))trip.withObd++;
                double air=value(c,6),front=value(c,7),other=value(c,8);
                if(Double.isFinite(air))trip.airSamples++;
                if(Double.isFinite(front) || Double.isFinite(other))trip.lambdaSamples++;
                if(recover)front=LegacyLambda.convert(front);
                trip.accept(f,Reading.recorded(value(c,4),value(c,5),air,front,other,
                        c.isNull(9)?fallback:c.getInt(9),value(c,10)));
            }
        }
        return trip;
    }
    static void invalidate(){cached=new ObdFuel();}
    private static String key(Store db,int family){
        return db.vehicleArg()+"_"+family+"_"+VwCluster.golfTdi(db)+"_"+db.query("SELECT COUNT(*) AS n,MAX(ended) AS end,MAX(id) AS last,SUM(meters) AS m "+
                "FROM trips WHERE vehicle_id=? AND ended IS NOT NULL",db.vehicleArg()).toString();
    }
    static ObdFuel current(Store db,int selected){
        ObdFuel data=cached;
        return Edition.OBD && data.signature.equals(key(db,FuelArchive.family(selected)))?data:new ObdFuel();
    }
    // Scan on a worker once after a trip ends or the vehicle changes, outside UI drawing.
    static void prepare(MainActivity a,Store db,View host,Runnable refreshed){
        if(!Edition.OBD)return;
        String vehicle=db.vehicleArg();
        int family=FuelArchive.family(FuelArchive.selection(db));
        String signature=key(db,family);
        if(cached.signature.equals(signature))return;
        host.post(()->{
            if(!host.isAttachedToWindow())return;
            new Thread(()->{
                try(Store worker=new Store(a.getApplicationContext())){
                    ObdFuel data=scan(worker,vehicle,family);
                    data.signature=signature;
                    a.runOnUiThread(()->{
                        if(a.isFinishing() || a.isDestroyed() || !host.isShown() || !vehicle.equals(db.vehicleArg())
                                || family!=FuelArchive.family(FuelArchive.selection(db)) || !signature.equals(key(db,family)))return;
                        cached=data;
                        refreshed.run();
                    });
                }catch(android.database.SQLException unavailable){android.util.Log.w("Spurfalke","OBD-Auswertung nicht verfügbar");}
            },"OBD-Verbrauch").start();
        });
    }
}
