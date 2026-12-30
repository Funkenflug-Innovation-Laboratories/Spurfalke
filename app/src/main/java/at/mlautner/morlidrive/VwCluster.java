package at.mlautner.morlidrive;

import java.io.IOException;
import java.util.Locale;

/** Optional, fixed VW read requests for a single CAR profile. */
final class VwCluster {
    interface Link { String send(String command) throws IOException; }
    final long vehicle;
    final double capacity;
    private boolean checked,unavailable;
    private enum Fuel {
        CLUSTER("2206",false,1,1), CLUSTER_FINE("229A",false,2,8),
        PERCENT("F42F",true,1,255), VOLUME("14B4",true,2,100), LEVEL("24FC",true,2,10),
        DASH_VOLUME("22B0",false,2,10);
        final String did;
        final boolean engine;
        final int bytes,divisor;
        Fuel(String did,boolean engine,int bytes,int divisor){
            this.did=did;this.engine=engine;this.bytes=bytes;this.divisor=divisor;
        }
        Fuel next(){return ordinal()+1<values().length?values()[ordinal()+1]:null;}
    }
    private Fuel source=Fuel.CLUSTER;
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
        return readValue(reply,did,1,"77E");
    }

    private static int readValue(String reply,String did,int bytes,String ecu){
        String prefix="62"+did;
        for(String row:reply.toUpperCase(Locale.ROOT).split("[\r\n]+")){
            String t=row.replaceAll("\\s","");
            if(t.startsWith(ecu))t=t.substring(3);
            t=ObdCodec.singleFrame(t,prefix);
            if(t.length()==6+bytes*2 && t.startsWith(prefix) && t.matches("[0-9A-F]+"))
                return Integer.parseInt(t.substring(6),16);
        }
        return -1;
    }

    private static boolean unsupported(String reply,String ecu){
        for(String row:reply.toUpperCase(Locale.ROOT).split("[\r\n]+")){
            String t=row.replaceAll("\\s","");
            if(t.startsWith(ecu))t=t.substring(3);
            if(ObdCodec.singleFrame(t,"7F22").equals("7F2231"))return true;
        }
        return false;
    }

    // The ELM numbers long replies, with a byte count on the preceding line.
    // The 22B0 fuel field occupies bytes 42 and 43 after the service and DID.
    static int dashVolume(String response){
        int length=-1,index=0;
        StringBuilder body=new StringBuilder();
        for(String row:response.toUpperCase(Locale.ROOT).split("[\r\n]+")){
            String s=row.replaceAll("\\s","");
            if(s.isEmpty() || s.equals("2222B0"))continue;
            if(length<0 && s.matches("[0-9A-F]{3}")){
                length=Integer.parseInt(s,16);
                if(length<47 || length>111)return -1;
            }else if(s.matches("[0-9A-F]:([0-9A-F]{2}){1,7}") && Character.digit(s.charAt(0),16)==index){
                if(body.length()!=(index==0?0:12+(index-1)*14))return -1;
                body.append(s.substring(2));index++;
            }else return -1;
        }
        if(length<47 || body.indexOf("6222B0")!=0 || body.length()<length*2 ||
                body.length()>length*2+12)return -1;
        return Integer.parseInt(body.substring(90,94),16);
    }

    // Only advance after an explicit "request out of range". Do not switch
    // addresses on a timeout, invalid value or refused access.
    private void readFuel(Link link,long now)throws IOException{
        String ecu=source.engine?"7E8":"77E";
        String answer=link.send("22"+source.did);
        if(source==Fuel.CLUSTER && unsupported(answer,ecu)){
            source=Fuel.CLUSTER_FINE;
            answer=link.send("22229A");
        }
        if(unsupported(answer,ecu)){
            fuelState="Tank "+source.did+" abgelehnt";
            source=source.next();
            nextTank=now+1200;
            return;
        }
        int raw=source==Fuel.DASH_VOLUME?dashVolume(answer):readValue(answer,source.did,source.bytes,ecu);
        double scaled=raw/(double)source.divisor;
        boolean percent=source==Fuel.PERCENT;
        boolean valid=raw>=0 && (percent || raw<(source.bytes==1?255:65535) && scaled<=capacity);
        if(valid){
            String label=percent?"VW-Motorsteuergerät":source==Fuel.CLUSTER?raw+" l · VW":
                    String.format(Locale.GERMANY,"%.1f l · VW",scaled);
            tank=new Reading(percent?100*scaled:100*scaled/capacity,now,label);
        }
        fuelState="Tank "+source.did+" "+(valid?"gelesen":missing(answer));
        nextTank=now+(valid?7000:60000);
    }

    // Re-check the protocol on each connection. Never issue a diagnostic
    // request before both CAN addresses have been acknowledged by the ELM.
    void reconnect(){
        checked=unavailable=false;
        source=Fuel.CLUSTER;
        problem=fuelState=oilState="";
        tank=oil=null;
        nextTank=nextOil=0;
    }

    private static boolean ok(String reply){return "OK".equalsIgnoreCase(reply.trim());}

    void poll(Link link,long now,boolean needTank,boolean needOil)throws IOException{
        boolean fuel=needTank && source!=null && capacity>0 && now>=nextTank;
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
        boolean engine=fuel && source.engine;
        if(!ok(link.send(engine?"ATSH7E0":"ATSH714"))){
            if(engine){source=null;fuelState="Tank · Adapter lehnt Adresse ab";return;}
            problem="VW · Adapter lehnt Adresse ab";
            unavailable=true;
            return;
        }
        boolean filter=false;
        try{
            filter=ok(link.send(engine?"ATCRA7E8":"ATCRA77E"));
            if(!filter){
                if(engine){source=null;fuelState="Tank · Adapter lehnt Filter ab";return;}
                problem="VW · Adapter lehnt Filter ab";unavailable=true;return;
            }
            if(fuel)readFuel(link,now);
            if(temp && !engine){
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
