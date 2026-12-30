package at.mlautner.morlidrive;

import android.database.Cursor;

/** Recognize old front-sensor samples without modifying the recording or its backup. */
enum LegacyLambda {
    UNKNOWN, STANDARD, RANGE_32;

    // On the Golf VII TDI, raw 0x4fff repeats at the upper plateau (lambda ~10
    // with PID 4F = 32). Require the same plateau in a later, correctly scaled
    // recording of this vehicle. A low lambda alone never implies a scale.
    private static final int PLATEAU=0x4fff;

    static double convert(double standard){
        return standard*32768*32/65535.0;
    }

    static LegacyLambda scale(Store db,long id){
        String sql="SELECT s.pid_36,s.pid_81 FROM points p JOIN samples s ON s.point=p.id "+
                "WHERE p.trip=? AND s.pid_36 IS NOT NULL";
        int samples=0,hits=0;
        boolean low=false;
        LegacyLambda scale=UNKNOWN;
        try(Cursor c=db.getReadableDatabase().rawQuery(sql,new String[]{Long.toString(id)})){
            while(c.moveToNext()){
                if(!c.isNull(1) && c.getInt(1)!=4)return UNKNOWN;
                double value=c.getDouble(0);
                LegacyLambda grid=value<.9?STANDARD:RANGE_32;
                if(scale!=UNKNOWN && scale!=grid)return UNKNOWN;
                scale=grid;
                double raw=grid==STANDARD?value*32768:value*65535/32;
                long code=Math.round(raw);
                if(Math.abs(raw-code)>1e-6 || code<=0 || code>PLATEAU)return UNKNOWN;
                if(code==PLATEAU)hits++;
                if(code*32.0/65535>=.9 && code*32.0/65535<4)low=true;
                samples++;
            }
        }
        return samples>=10 && hits>=2 && low?scale:UNKNOWN;
    }

    // Single-trip preview/export. For the archive scan ObdFuel caches scales
    // and walks newest first so a reference trip is only checked once.
    static boolean recover(Store db,String vehicle,String trip){
        if(!vehicle.equals(db.vehicleArg()) || !VwCluster.golfTdi(db))return false;
        String sql="SELECT id,ended FROM trips WHERE vehicle_id=? AND id=? AND ended IS NOT NULL";
        long ended;
        try(Cursor c=db.getReadableDatabase().rawQuery(sql,new String[]{vehicle,trip})){
            if(!c.moveToFirst() || scale(db,c.getLong(0))!=STANDARD)return false;
            ended=c.getLong(1);
        }
        sql="SELECT id FROM trips WHERE vehicle_id=? AND started>? AND ended IS NOT NULL AND meters>0 ORDER BY started DESC";
        try(Cursor c=db.getReadableDatabase().rawQuery(sql,new String[]{vehicle,Long.toString(ended)})){
            while(c.moveToNext())if(scale(db,c.getLong(0))==RANGE_32)return true;
        }
        return false;
    }
}
