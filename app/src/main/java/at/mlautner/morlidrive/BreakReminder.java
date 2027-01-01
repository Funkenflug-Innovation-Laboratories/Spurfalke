package at.mlautner.morlidrive;

/** One sample per monotonic second. No coordinates or trip history are retained. */
final class BreakReminder {
    static final String PHRASE="erst mal eene roochen";
    static final int WINDOW=600, INTERVAL=7200, QUIET=2700;
    private final int[] speed=new int[WINDOW];
    private final boolean[] stop=new boolean[WINDOW];
    private int size,index,sum,slow,stops,drive;
    private long previous=-1, moving=-1, lastSpoken=-1;
    private boolean rolling;
    boolean trafficReason;

    void reset(){
        drive=0;
        previous=moving=lastSpoken=-1;
        forgetTraffic();
    }
    private void forgetTraffic(){
        rolling=false;
        size=index=sum=slow=stops=0;
    }
    boolean due(long nowMs,double kmh,boolean longTrip,boolean traffic){
        long now=nowMs/1000;
        if(!Double.isFinite(kmh) || kmh<0 || kmh>250){
            forgetTraffic();
            previous=-1;
            return false;
        }
        if(now==previous)return false;
        if(moving>=0 && now-moving>=TripEngine.STOP_MS/1000)reset();
        if(previous<0 || now-previous>5 || now<previous)forgetTraffic();
        else if(moving>=0 && now-moving<=60)drive+=(int)(now-previous);
        previous=now;
        if(kmh>=3)moving=now;
        if(size==WINDOW){
            sum-=speed[index];
            if(speed[index]<=20)slow--;
            if(stop[index])stops--;
        }else size++;
        int value=(int)Math.round(kmh);
        speed[index]=value;
        sum+=value;
        if(value<=20)slow++;
        if(value>=8)rolling=true;
        stop[index]=rolling && value<=2;
        if(stop[index]){stops++;rolling=false;}
        index=(index+1)%WINDOW;
        if(kmh<3 || lastSpoken>=0 && now-lastSpoken<QUIET)return false;
        boolean jam=size==WINDOW && stops>=3 && slow>=WINDOW*8/10 && sum<=WINDOW*18 && kmh<=20;
        trafficReason=traffic && jam;
        return longTrip && drive>=INTERVAL || trafficReason;
    }
    void spoken(long nowMs){
        lastSpoken=nowMs/1000;
        drive=0;
        forgetTraffic();
    }
}
