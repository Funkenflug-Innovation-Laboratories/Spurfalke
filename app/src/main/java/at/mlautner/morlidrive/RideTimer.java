package at.mlautner.morlidrive;

import java.util.Random;

/** Counts movement only. A stale GPS sample, a long gap or a stop earns no time. */
final class RideTimer {
    static final String KEY="rideFrequency",MIN="rideMinMinutes",MAX="rideMaxMinutes";
    static final int LIMIT=180;
    static boolean valid(int min,int max){return min>=1 && max>=min && max<=LIMIT;}
    enum Frequency {
        OFF("Aus",0,0,0),
        OFTEN("Oft · 1–2 Min.",45,60,120),
        NORMAL("Normal · 3–5 Min.",90,180,300),
        RARE("Selten · 8–12 Min.",480,480,720),
        RELAXED("Entspannt · 10–15 Min.",600,900),
        CUSTOM("Eigenes Intervall",600,900);
        final String label;
        final int fixedFirst,min,max;
        Frequency(String label,int min,int max){
            this(label,0,min,max);
        }
        Frequency(String label,int fixedFirst,int min,int max){
            this.label=label;this.fixedFirst=fixedFirst;this.min=min;this.max=max;
        }
        static Frequency of(String value){
            for(Frequency f:values())if(f.name().equals(value))return f;
            return OFF;
        }
    }

    private final Random random=new Random();
    private long previous=-1,remaining;
    private int lower,upper;
    private Frequency mode=Frequency.OFF;
    void reset(){previous=-1;mode=Frequency.OFF;remaining=0;}
    boolean due(long now,double kmh,Frequency selected){
        return due(now,kmh,selected,10,15);
    }
    boolean due(long now,double kmh,Frequency selected,int minMinutes,int maxMinutes){
        boolean custom=selected==Frequency.CUSTOM && valid(minMinutes,maxMinutes);
        int min=custom?minMinutes*60:selected.min;
        int max=custom?maxMinutes*60:selected.max;
        if(mode!=selected || lower!=min || upper!=max){
            mode=selected;lower=min;upper=max;previous=-1;
            if(mode.fixedFirst>0)remaining=1000L*mode.fixedFirst;
            else restart();
        }
        if(mode==Frequency.OFF || !Double.isFinite(kmh) || kmh<8 || kmh>250){
            previous=-1;return false;
        }
        if(previous>=0 && now>previous && now-previous<=3000)remaining-=now-previous;
        previous=now;
        return remaining<=0;
    }
    void restart(){
        remaining=1000L*(lower+random.nextInt(upper-lower+1));
    }
}
