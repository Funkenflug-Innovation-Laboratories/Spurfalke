package at.mlautner.morlidrive;

import java.io.IOException;
import java.util.Locale;

/** Optional, read-only instrument cluster fallback for a single CAR profile.
 * The cluster reports litres, not a standardized OBD fuel percentage. */
final class VwCluster {
    interface Link { String send(String command) throws IOException; }
    final long vehicle;
    final double capacity;
    private boolean checked,unavailable;
    private long nextTank,nextOil;
    Reading tank,oil;
    private String problem="",fuelState="",oilState="";

    String status(){
        if(!problem.isEmpty())return problem;
        if(fuelState.isEmpty() && oilState.isEmpty())return "";
        return "VW · "+fuelState+(!fuelState.isEmpty() && !oilState.isEmpty()?" · ":"")+oilState;
    }

    private static String missing(String response){
        String s=response.toUpperCase(Locale.ROOT).replaceAll("\\s","");
        if(s.contains("NODATA"))return "keine Antwort";
        if(s.contains("7F22"))return "abgelehnt";
        return "ungültige Antwort";
    }

    VwCluster(long vehicle,double capacity){
        this.vehicle=vehicle;
        this.capacity=capacity;
    }

    static final class Reading {
        final double value;
        final long at;
        final String label;
        Reading(double value,long at,String label){
            this.value=value;this.at=at;this.label=label;
        }
        boolean fresh(long now){return now>=at && now-at<=15000;}
    }

    static int readByte(String reply,String did){
        String prefix="62"+did;
        for(String row:reply.toUpperCase(Locale.ROOT).split("[\r\n]+")){
            String t=row.replaceAll("\\s","");
            if(t.startsWith("77E"))t=t.substring(3);
            t=ObdCodec.singleFrame(t,prefix);
            if(t.length()==8 && t.startsWith(prefix) && t.matches("[0-9A-F]{8}"))
                return Integer.parseInt(t.substring(6),16);
        }
        return -1;
    }

    // Re-check the protocol on each connection. Never issue a diagnostic
    // request before both CAN addresses have been acknowledged by the ELM.
    void reconnect(){
        checked=unavailable=false;
        problem=fuelState=oilState="";
        tank=oil=null;
        nextTank=nextOil=0;
    }

    private static boolean ok(String reply){return "OK".equalsIgnoreCase(reply.trim());}

    void poll(Link link,long now,boolean needTank,boolean needOil)throws IOException{
        boolean fuel=needTank && capacity>0 && now>=nextTank;
        boolean temp=needOil && now>=nextOil;
        if(unavailable || !(fuel || temp))return;
        if(!checked){
            checked=true;
            if(!link.send("ATDPN").trim().matches("(?i)A?6")){
                problem="VW · CAN-Protokoll 6 fehlt";
                unavailable=true;
                return;
            }
        }
        if(!ok(link.send("ATSH714"))){
            problem="VW · Adapter lehnt Adresse ab";
            unavailable=true;
            return;
        }
        boolean filter=false;
        try{
            filter=ok(link.send("ATCRA77E"));
            if(!filter){problem="VW · Adapter lehnt Filter ab";unavailable=true;return;}
            if(fuel){
                String answer=link.send("222206");
                int litres=readByte(answer,"2206");
                boolean valid=litres>=0 && litres<255 && litres<=capacity;
                if(valid)tank=new Reading(100.0*litres/capacity,now,litres+" l · VW");
                fuelState="Tank "+(valid?"gelesen":missing(answer));
                nextTank=now+(valid?7000:60000);
            }
            if(temp){
                String answer=link.send("22202F");
                int degrees=readByte(answer,"202F")-58;
                boolean valid=degrees>=-40 && degrees<=180;
                if(valid)oil=new Reading(degrees,now,"VW-Kombiinstrument");
                oilState="Öl "+(valid?"gelesen":missing(answer));
                nextOil=now+(valid?4000:60000);
            }
        }finally{
            // If restoration fails, reconnect with ATZ before any Mode 01 poll.
            boolean restored=ok(link.send("ATSH7DF"));
            if(filter)restored&=ok(link.send("ATCRA"));
            if(!restored)throw new IOException("OBD-Standardadresse nicht bestätigt");
        }
    }
}
