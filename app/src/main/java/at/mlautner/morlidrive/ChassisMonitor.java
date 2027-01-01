package at.mlautner.morlidrive;

import android.os.SystemClock;
import java.io.IOException;

/** Optional read-only sampling on the adapter thread. Only Golf VII profiles opt in. */
final class ChassisMonitor {
    interface Listen {String read() throws IOException;}
    static final int ABS=1,TC=2,ESP=32;
    static final int BRAKES=1,HALDEX=2;
    static final class Sample {
        final long vehicle,at;
        final int value;
        Sample(long vehicle,long at,int value){this.vehicle=vehicle;this.at=at;this.value=value;}
        int fresh(long id,long now){return id==vehicle && at<=now && now-at<=3000?value:-1;}
    }
    private static volatile Sample brakes,clutch;
    static int value(boolean drive,long id,long now){
        Sample s=drive?clutch:brakes;
        return s==null?-1:s.fresh(id,now);
    }
    private static final class Config {
        final long vehicle;
        final int mode;
        Config(long v,int m){vehicle=v;mode=m;}
    }
    private volatile Config config=new Config(-1,0);
    private Config last;
    private long nextBrakes,nextClutch,backoff;
    private int misses,missingClutch;

    static int mode(Store db){
        return ("1".equals(db.get(Cockpit97.key(db,"espRead"),"0"))?BRAKES:0) |
                ("1".equals(db.get(Cockpit97.key(db,"haldexRead"),"0"))?HALDEX:0);
    }
    void configure(Store db,long vehicle){
        int mode=vehicle<0?0:mode(db);
        if(vehicle!=config.vehicle || mode!=config.mode){
            config=new Config(vehicle,mode);
            disconnect();
        }
    }
    void disconnect(){brakes=clutch=null;}
    private static boolean ok(Awd.Link link,String cmd)throws IOException{
        return "OK".equalsIgnoreCase(link.send(cmd).trim());
    }
    static int observe(Awd.Link link,Listen listen)throws IOException{
        try{
            if(!ok(link,"ATH1") || !ok(link,"ATCAF0") || !ok(link,"ATCRA0FD"))return -1;
            return decode(listen.read());
        }finally{
            boolean reset=ok(link,"ATCRA");
            reset&=ok(link,"ATCAF1");
            reset&=ok(link,"ATH0");
            if(!reset)throw new IOException("CAN-Filter nicht zurückgesetzt");
        }
    }
    void poll(Awd.Link link,Listen listen)throws IOException{
        Config wanted=config;
        if(wanted.mode==0)return;
        long now=SystemClock.elapsedRealtime();
        if(wanted!=last){
            nextBrakes=nextClutch=backoff=0;
            misses=missingClutch=0;
            last=wanted;
        }
        if(now<backoff)return;
        boolean esp=(wanted.mode&BRAKES)!=0 && now>=nextBrakes;
        boolean awd=(wanted.mode&HALDEX)!=0 && now>=nextClutch;
        if(!esp && !awd)return;
        // A timeout or failed filter reset must not cause a reconnect loop.
        backoff=now+120000;
        if(!link.send("ATDPN").trim().matches("(?i)A?6"))return;
        if(esp && (!awd || nextBrakes<=nextClutch)){
            int v=observe(link,listen);
            now=SystemClock.elapsedRealtime();
            if(wanted!=config)return;
            brakes=new Sample(wanted.vehicle,now,v);
            misses=v<0?misses+1:0;
            nextBrakes=now+(misses>=3?60000:650);
        }else{
            int v=Awd.modulation(link);
            now=SystemClock.elapsedRealtime();
            if(wanted!=config)return;
            clutch=new Sample(wanted.vehicle,now,v);
            missingClutch=v<0?missingClutch+1:0;
            nextClutch=now+(missingClutch>=3?60000:1100);
        }
        backoff=0;
    }

    // VW MQB ESP_21 (0x0FD), CRC-8/H2F data IDs and signal positions per opendbc.
    private static final int[] DATA={180,239,248,73,30,229,194,192,151,25,60,201,241,152,214,97};
    private static int step(int state,int data){
        int n=state^data;
        for(int i=0;i<8;i++)n=((n<<1)^((n&128)!=0?0x2f:0))&255;
        return n;
    }
    static int decode(String lines){
        int previous=-1,flags=0,prior=0;
        boolean verified=false;
        for(String row:lines.split("[\\r\\n]+")){
            String line=row.replace(" ","").toUpperCase(java.util.Locale.ROOT);
            if(!line.matches("0FD[0-9A-F]{16}"))continue;
            int[] d=new int[8];
            for(int i=0;i<8;i++)d[i]=Integer.parseInt(line.substring(3+2*i,5+2*i),16);
            int counter=d[1]&15;
            int crc=255;
            for(int i=1;i<8;i++)crc=step(crc,d[i]);
            if((step(crc,DATA[counter])^255)!=d[0] || (d[2]&128)!=0){previous=-1;continue;}
            if(previous>=0 && counter==((previous+1)&15)){
                verified=true;
                flags|=d[7] | prior;
            }
            previous=counter;
            prior=d[7];
        }
        return verified?flags&(ABS|TC|ESP):-1;
    }
}
