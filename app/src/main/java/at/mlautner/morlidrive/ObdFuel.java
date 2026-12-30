package at.mlautner.morlidrive;

import android.database.Cursor;
import android.view.View;
import java.util.*;

/** Fuel integral over adjacent stored samples of one trip. No gap is treated as zero flow. */
final class ObdFuel {
    static final int LIMIT=100;
    static final class Trip {
        final double meters;
        double matched,litres,idleLitres,observedSeconds,movingSeconds;
        int points,direct,mass,air;
        TripEngine.Fix previous;
        double lastFlow=Double.NaN;
        Trip(double meters){this.meters=meters;}
        void accept(TripEngine.Fix f,double flow,int source){
            points++;
            if(!Double.isFinite(flow) || flow<0 || flow>60)flow=Double.NaN;
            if(Double.isFinite(flow)){
                if(source==1)direct++;
                else if(source==2)mass++;
                else air++;
            }
            if(previous!=null){
                double dt=(f.wall-previous.wall)/1000d;
                boolean moving=f.kmh>=3;
                if(dt>0 && moving)movingSeconds+=dt;
                if(dt>0 && dt<=5 && Double.isFinite(lastFlow) && Double.isFinite(flow)){
                    double distance=TripEngine.meters(previous,f);
                    if(distance<=Math.max(35,85*dt)){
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
            lastFlow=flow;
        }
        double rate(){return matched>0?litres*100000/matched:Double.NaN;}
        boolean usable(){
            return Math.round(matched)>=250 && meters>0 && matched+.001>=meters*.80 && matched<=meters*1.10
                    && movingSeconds>0 && observedSeconds>=movingSeconds*.80 && rate()>0 && rate()<=100;
        }
    }
    final Map<Long,Trip> trips=new HashMap<>();
    private String signature="";
    private static volatile ObdFuel cached=new ObdFuel();
    double totalMeters,matched,litres,acceptedMeters,acceptedLitres,idle;
    int accepted,direct,mass,air;
    boolean estimated;
    void finish(long id,Trip t){
        if(t==null)return;
        t.previous=null;
        trips.put(id,t);
        totalMeters+=t.meters;
        matched+=t.matched;
        litres+=t.litres;
        direct+=t.direct;mass+=t.mass;air+=t.air;
        if(t.usable()){
            accepted++;
            acceptedMeters+=t.matched;
            acceptedLitres+=t.litres;
            idle+=t.idleLitres;
            estimated|=t.mass+t.air>0;
        }
    }
    double average(){return Math.round(acceptedMeters)>=5000?acceptedLitres*100000/acceptedMeters:Double.NaN;}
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
        int fallback=family==FuelArchive.DIESEL?4:family==FuelArchive.PETROL?1:0;
        String sql="SELECT t.id,t.meters,p.time,p.lat,p.lon,p.kmh,s.flow,s.pid_157,s.pid_16,s.pid_36,s.pid_52,s.pid_81 "+
                "FROM (SELECT id,meters FROM trips WHERE vehicle_id=? AND ended IS NOT NULL AND meters>0 "+
                "ORDER BY ended DESC,id DESC LIMIT "+LIMIT+") t LEFT JOIN points p ON t.id=p.trip "+
                "LEFT JOIN samples s ON s.point=p.id ORDER BY t.id,p.id";
        Trip trip=null;
        long last=-1;
        try(Cursor c=db.getReadableDatabase().rawQuery(sql,new String[]{vehicle})){
            while(c.moveToNext()){
                long id=c.getLong(0);
                if(last!=id){
                    result.finish(last,trip);last=id;
                    trip=new Trip(c.getDouble(1));
                }
                if(c.isNull(2))continue;
                long time=c.getLong(2);
                TripEngine.Fix f=new TripEngine.Fix(time,time,c.getDouble(3),c.getDouble(4),c.getDouble(5),1);
                int type=c.isNull(11)?fallback:c.getInt(11);
                int source=1;
                double flow=value(c,6);
                if(!Double.isFinite(flow) && (type==4 || type==1)){
                    source=2;
                    flow=value(c,7)*3600/(type==4?832:745);
                    if(!Double.isFinite(flow)){
                        source=3;
                        flow=fromAir(value(c,8),value(c,9),type);
                        if(!Double.isFinite(flow))flow=fromAir(value(c,8),value(c,10),type);
                    }
                }
                trip.accept(f,flow,source);
            }
        }
        result.finish(last,trip);
        return result;
    }
    private static String key(Store db,int family){
        return db.vehicleArg()+"_"+family+"_"+db.query("SELECT COUNT(*) AS n,MAX(ended) AS end,MAX(id) AS last,SUM(meters) AS m "+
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
