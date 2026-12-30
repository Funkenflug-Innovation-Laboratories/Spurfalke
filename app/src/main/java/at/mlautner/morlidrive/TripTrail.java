package at.mlautner.morlidrive;

import java.util.ArrayList;
import java.util.List;

/** Main-thread GPS trail. The service appends, each map follows at its own pace. */
final class TripTrail {
    private static final int CAPACITY=3000;
    private final List<TripEngine.Fix> points = new ArrayList<>();
    private long revision;
    int size(){return points.size();}
    TripEngine.Fix get(int i){return points.get(i);}
    long revision(){return revision;}

    void clear(){
        points.clear();
        revision++;
    }
    void resume(Store db,long trip,long wall,long mono){
        clear();
        try(android.database.Cursor c=db.getReadableDatabase().rawQuery(
                "SELECT time,lat,lon,kmh,accuracy FROM points WHERE trip=? ORDER BY time DESC,id DESC LIMIT "+CAPACITY,
                new String[]{Long.toString(trip)})){
            if(c.moveToLast())do{
                long time=c.getLong(0);
                if(time<=wall)add(new TripEngine.Fix(mono-(wall-time),time,c.getDouble(1),c.getDouble(2),
                        c.getDouble(3),c.getDouble(4)));
            }while(c.moveToPrevious());
        }
    }
    void add(TripEngine.Fix fix){
        if(!fix.valid() || (size()>0 && get(size()-1).mono>=fix.mono))return;
        if(size()>=CAPACITY){
            points.subList(0,250).clear();
            revision++;
        }
        // Do not keep a second copy of the trip's sensor records alive.
        points.add(new TripEngine.Fix(fix.mono,fix.wall,fix.lat,fix.lon,fix.kmh,fix.accuracy));
    }
    boolean startsSegment(int i){
        if(i==0)return true;
        TripEngine.Fix a=get(i-1),b=get(i);
        long dt=b.mono-a.mono;
        return dt>5000 || TripEngine.meters(a,b)>Math.max(35,dt*.085);
    }
}
