package at.mlautner.morlidrive;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/** Service 01, PID 8B. Only an explicit status change confirms completion. */
final class Regeneration {
    static final int UNKNOWN=-2, UNSUPPORTED=-1, INACTIVE=0, ACTIVE=1;
    static final long MAX_GAP=8000;
    static final int DPF=1, NOX=4;
    final Channel dpf=new Channel("DPF",DPF),cat=new Channel("NOₓ-Kat",NOX);
    private long owner=-1;

    static int state(String payload,int mask){
        if(payload==null || !ObdDetails.complete(payload,7) || !payload.matches("[0-9A-F]+"))return UNKNOWN;
        if((Integer.parseInt(payload.substring(0,2),16)&mask)==0)return UNSUPPORTED;
        return (Integer.parseInt(payload.substring(2,4),16)&mask)==0?INACTIVE:ACTIVE;
    }

    private static String stamp(long wall,String pattern){
        return new SimpleDateFormat(pattern,Locale.GERMANY).format(new Date(wall));
    }

    static final class Channel {
        final String label;
        final int mask;
        int state=UNKNOWN;
        long last=-1,started=-1,finished=-1;
        String first="",summary="";
        boolean observedStart;

        Channel(String label,int mask){this.label=label;this.mask=mask;}
        void reset(){
            state=UNKNOWN;
            last=started=finished=-1;
            first=summary="";
            observedStart=false;
        }
        int current(long now){
            return last>=0 && now>=last && now-last<=MAX_GAP?state:UNKNOWN;
        }
        String duration(long now){
            long seconds=Math.max(0,now-started)/1000;
            return String.format(Locale.GERMANY,"%02d:%02d",seconds/60,seconds%60);
        }
        boolean accept(String payload,long at,long wall){
            if(at<0 || at<=last)return false;
            int before=current(at),next=Regeneration.state(payload,mask);
            last=at;
            state=next;
            if(next==ACTIVE && before!=ACTIVE){
                observedStart=before==INACTIVE;
                started=at;
                first=stamp(wall,"HH:mm:ss");
                finished=-1;
            }
            if(next==INACTIVE && before==ACTIVE){
                finished=at;
                summary=stamp(wall,"dd.MM. HH:mm:ss")+" · "+(observedStart?"":"mind. ")+duration(at)+" min";
                return true;
            }
            return false;
        }
        String banner(long now){
            if(current(now)==ACTIVE)return label+" · Regeneration läuft · "+(observedStart?"":"≥ ")+duration(now)+" min";
            if(current(now)==INACTIVE && finished>=0 && now-finished<20000)return label+" · Regeneration beendet";
            return "";
        }
        String detail(long now){
            String text=label+" · ";
            switch(current(now)){
                case ACTIVE:return text+"Regeneration läuft\n"+(observedStart?"Start ":"Beobachtet ab ")+first+" · "+duration(now)+" min";
                case UNSUPPORTED:return text+"Status nicht gemeldet";
                case INACTIVE:text+="keine Regeneration";break;
                default:text+="kein aktueller Status";
            }
            return summary.isEmpty()?text:text+"\nLetztes Ende "+summary;
        }
    }

    void clear(){
        owner=-1;
        dpf.reset();
        cat.reset();
    }

    void collect(Store store,long vehicle,long now,ObdClient.Snapshot data){
        if(owner!=vehicle){
            clear();
            owner=vehicle;
            dpf.summary=store.get("regen_dpf_"+vehicle,"");
            cat.summary=store.get("regen_nox_"+vehicle,"");
        }
        Long at=data==null?null:data.times.get(0x8B);
        if(at==null || now<at || now-at>MAX_GAP){
            if(at==null || now>=at)dpf.state=cat.state=UNKNOWN;
            return;
        }
        String payload=data.raw.get(0x8B);
        long wall=System.currentTimeMillis()-(now-at);
        boolean filterEnded=dpf.accept(payload,at,wall);
        boolean catEnded=cat.accept(payload,at,wall);
        if((filterEnded || catEnded) && Telemetry.enabled(store)){
            if(filterEnded)store.set("regen_dpf_"+vehicle,dpf.summary);
            if(catEnded)store.set("regen_nox_"+vehicle,cat.summary);
        }
    }

    String banner(long vehicle,long now){
        if(vehicle!=owner)return "";
        String filter=dpf.banner(now),nox=cat.banner(now);
        return filter.isEmpty()?nox:nox.isEmpty()?filter:filter+"\n"+nox;
    }

    String details(long vehicle,long now){
        if(vehicle!=owner || dpf.last<0 && dpf.summary.isEmpty() && cat.summary.isEmpty())return "";
        return dpf.detail(now)+"\n"+cat.detail(now);
    }
}
