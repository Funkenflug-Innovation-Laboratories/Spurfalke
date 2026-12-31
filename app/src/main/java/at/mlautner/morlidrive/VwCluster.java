package at.mlautner.morlidrive;

import java.io.IOException;
import java.util.Locale;

/** Optional, fixed VW read requests for a single CAR profile. */
final class VwCluster {
    interface Link { String send(String command) throws IOException; }
    final long vehicle;
    final double capacity;
    final boolean golfTdi;
    private boolean checked,unavailable;
    private enum Fuel {
        CLUSTER("2206",false,1,1), CLUSTER_FINE("229A",false,2,8),
        PERCENT("F42F",true,1,255), VOLUME("14B4",true,2,100), LEVEL("24FC",true,2,10),
        ENGINE_FINE("100C",true,2,100), DASH_VOLUME("22B0",false,2,10);
        final String did;
        final boolean engine;
        final int bytes,divisor;
        Fuel(String did,boolean engine,int bytes,int divisor){
            this.did=did;this.engine=engine;this.bytes=bytes;this.divisor=divisor;
        }
        Fuel next(){return ordinal()+1<values().length?values()[ordinal()+1]:null;}
    }
    private Fuel source=Fuel.CLUSTER;
    private long nextTank,nextOil,nextRange;
    private boolean directedTank;
    private String rangeState="",probeState="";
    Reading range,tankProbe;
    private int oilMisses,shortEngineReplies;
    Reading tank,oil;
    Reading injection;
    private long nextInjection;
    private String injectionState="";
    private String problem="",fuelState="",oilState="";

    String status(){
        if(!problem.isEmpty())return problem;
        java.util.List<String> parts=new java.util.ArrayList<>();
        for(String part:new String[]{fuelState,rangeState,oilState,injectionState,probeState})if(!part.isEmpty())parts.add(part);
        return parts.isEmpty()?"":"VW · "+String.join(" · ",parts);
    }

    String tankStatus(){
        if(!problem.isEmpty())return problem;
        if(!(capacity>0))return "Für VW-Literwerte fehlt das Tankvolumen.";
        return fuelState;
    }

    private static String missing(String response){
        String s=response.toUpperCase(Locale.ROOT).replaceAll("\\s","");
        if(s.contains("NODATA"))return "keine Antwort";
        if(s.contains("7F22"))return "abgelehnt";
        return "ungültige Antwort";
    }

    VwCluster(long vehicle,double capacity){
        this(vehicle,capacity,false);
    }
    VwCluster(long vehicle,double capacity,boolean golfTdi){
        this.vehicle=vehicle;
        this.capacity=capacity;
        this.golfTdi=golfTdi;
    }
    static boolean golfTdi(Store db){
        String model=db.get(Cockpit97.key(db,"model"),"");
        return "CAR".equals(BuildConfig.EDITION) && FuelArchive.family(FuelArchive.selection(db))==FuelArchive.DIESEL
                && (model.equals("golf7") || model.equals("golf7-variant") || model.equals("golf7-gtd"));
    }

    static final class Reading {
        final double value;
        final long at;
        final String label;
        private final long lifetime;
        Reading(double value,long at,String label){this(value,at,label,15000);}
        Reading(double value,long at,String label,long lifetime){
            this.value=value;this.at=at;this.label=label;this.lifetime=lifetime;
        }
        boolean fresh(long now){return now>=at && now-at<=lifetime;}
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
                if(length<47)return -1;
            }else if(s.matches("[0-9A-F]:([0-9A-F]{2}){1,7}") && Character.digit(s.charAt(0),16)==index%16){
                if(body.length()!=(index==0?0:12+(index-1)*14))return -1;
                body.append(s.substring(2));index++;
            }else return -1;
        }
        if(length<47 || body.indexOf("6222B0")!=0 || body.length()<length*2 ||
                index!=(length+7)/7)return -1;
        return Integer.parseInt(body.substring(90,94),16);
    }

    // Expose lengths only, never the contents of an unrecognised dashboard block.
    private static String blockStatus(String reply){
        int length=-1,bytes=0;
        boolean matched=false;
        for(String row:reply.toUpperCase(Locale.ROOT).split("[\r\n]+")){
            String s=row.replaceAll("\\s","");
            if(s.matches("[0-9A-F]{3}"))length=Integer.parseInt(s,16);
            if(s.startsWith("0:6222B0"))matched=true;
            if(s.matches("[0-9A-F]:[0-9A-F]+"))bytes+=(s.length()-2)/2;
        }
        return matched?"Block "+bytes+"/"+length+" Byte":missing(reply);
    }

    // Apart from an explicit "request out of range", only a repeated positive
    // 100C reply of a different width can select the cluster fallback.
    private void readFuel(Link link,long now)throws IOException{
        String ecu=source.engine?"7E8":"77E";
        // The functional 7DF request can go unanswered. Try the same standard
        // PID once on the selected engine address before its UDS alternative.
        if(golfTdi && source==Fuel.PERCENT){
            String reply=link.send("012F");
            double pct=directedPercent(reply);
            if(Double.isFinite(pct)){
                directedTank=true;
                tank=new Reading(pct,now,"OBD 2F · VW-Motorsteuergerät");
                fuelState="Tank 2F direkt gelesen";
                nextTank=now+7000;
                return;
            }
            if(directedTank){
                nextTank=now+5000;
                fuelState="Tank 2F direkt · keine Antwort";
                return;
            }
            probeState="2F direkt ohne Messwert";
        }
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
        if(source==Fuel.ENGINE_FINE){
            // Some ECUs answer this DID with one byte. Its unit is unknown.
            // Never interpret that byte as a percentage or as litres.
            String one=answer.trim().toUpperCase(Locale.ROOT).replaceFirst("^22100C[\\r\\n]+","");
            if(raw<0 && !one.contains("\r") && !one.contains("\n") && readValue(one,"100C",1,ecu)>=0){
                fuelState="Tank 100C · 1 statt 2 Datenbytes";
                probeState="100C kurz";
                if(++shortEngineReplies>=2 && tank==null){
                    source=Fuel.DASH_VOLUME;
                    nextTank=now+1200;
                }else nextTank=now+30000;
                return;
            }
            shortEngineReplies=0;
        }
        // On the Golf VII TDI this field can alternate between 6400 and
        // 6464. Even an in-bounds value is not proof of the layout or units.
        if(golfTdi && source==Fuel.DASH_VOLUME){
            tankProbe=raw>=0 && raw<65535?new Reading(raw,now,"22B0",45000):null;
            fuelState=tankProbe==null?"Tank 22B0 · kein Prüfwert":
                    String.format(Locale.ROOT,"Tank 22B0 · Einheit offen (%04X)",raw);
            nextTank=now+30000;
            return;
        }
        double scaled=raw/(double)source.divisor;
        boolean percent=source==Fuel.PERCENT;
        boolean valid=raw>=0 && (percent || raw<(source.bytes==1?255:65535) && scaled<=capacity);
        if(valid){
            String label=percent?"VW-Motorsteuergerät":source==Fuel.CLUSTER?raw+" l · VW":
                    String.format(Locale.GERMANY,"%.1f l · VW",scaled);
            tank=new Reading(percent?100*scaled:100*scaled/capacity,now,label,source==Fuel.DASH_VOLUME?40000:15000);
        }
        boolean block=source==Fuel.DASH_VOLUME;
        fuelState="Tank "+source.did+" "+(valid?"gelesen":raw==65535?"nicht verfügbar":
                raw>=0?String.format(Locale.ROOT,"außerhalb Tankgröße (%04X)",raw):
                block?blockStatus(answer):missing(answer));
        nextTank=now+(valid?(block?30000:7000):60000);
    }

    static double directedPercent(String reply){
        String s=reply.trim().toUpperCase(Locale.ROOT).replaceFirst("^012F[\\r\\n]+","");
        if(s.contains("\r") || s.contains("\n"))return Double.NaN;
        s=s.replaceAll("\\s","");
        if(s.startsWith("7E8"))s=s.substring(3);
        s=ObdCodec.singleFrame(s,"412F");
        return s.matches("412F[0-9A-F]{2}")?Integer.parseInt(s.substring(4),16)*100d/255:Double.NaN;
    }

    private void readRange(Link link,long now)throws IOException{
        String answer=link.send("222294");
        int km=readValue(answer,"2294",2,"77E");
        boolean valid=km>=0 && km<=2000;
        if(valid)range=new Reading(km,now,"VW-Kombiinstrument",40000);
        rangeState="Reichweite 2294 "+(valid?"gelesen":km>=0?"ungültig":missing(answer));
        nextRange=unsupported(answer,"77E")?Long.MAX_VALUE:now+(valid?30000:60000);
    }

    // Re-check the protocol on each connection. Never issue a diagnostic
    // request before both CAN addresses have been acknowledged by the ELM.
    void reconnect(){
        checked=unavailable=false;
        source=Fuel.CLUSTER;
        problem=fuelState=oilState="";
        tank=oil=range=tankProbe=null;
        directedTank=false;
        rangeState=probeState="";
        nextRange=0;
        injection=null;injectionState="";nextInjection=0;
        oilMisses=shortEngineReplies=0;
        nextTank=nextOil=0;
    }

    private static boolean ok(String reply){return "OK".equalsIgnoreCase(reply.trim());}

    // Golf VII diesel, mean injection quantity (not the individual cylinder corrections).
    // The adapter must confirm both directed CAN addresses before the read.
    void pollInjection(Link link,long now)throws IOException{
        if(!golfTdi || unavailable || now<nextInjection)return;
        nextInjection=now+30000;
        if(!checked){
            if(!link.send("ATDPN").trim().matches("(?i)A?6"))return;
            checked=true;
        }
        if(!ok(link.send("ATSH7E0")))return;
        boolean filter=false;
        try{
            filter=ok(link.send("ATCRA7E8"));
            if(!filter)return;
            String answer=link.send("221139");
            int raw=readValue(answer,"1139",2,"7E8");
            double mg=(short)raw*.01;
            if(raw>=0 && mg>=0 && mg<=150){
                injection=new Reading(mg,android.os.SystemClock.elapsedRealtime(),"VW · mittlere Einspritzmenge");
                injectionState="Einspritzmenge gelesen";
                nextInjection=now+750;
            }else{
                injection=null;
                injectionState="Einspritzmenge "+missing(answer);
                if(answer.toUpperCase(Locale.ROOT).replaceAll("\\s","").contains("7F22"))nextInjection=Long.MAX_VALUE;
            }
        }finally{
            boolean restored=ok(link.send("ATSH7DF"));
            if(filter)restored&=ok(link.send("ATCRA"));
            if(!restored)throw new IOException("OBD-Standardadresse nicht bestätigt");
        }
    }

    void poll(Link link,long now,boolean needTank,boolean needOil)throws IOException{
        boolean fuel=needTank && source!=null && capacity>0 && now>=nextTank;
        boolean temp=needOil && now>=nextOil;
        boolean distance=golfTdi && now>=nextRange;
        if(unavailable || !(fuel || temp || distance))return;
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
        boolean filter=false,manualFlow=false;
        try{
            filter=ok(link.send(engine?"ATCRA7E8":"ATCRA77E"));
            if(!filter){
                if(engine){source=null;fuelState="Tank · Adapter lehnt Filter ab";return;}
                problem="VW · Adapter lehnt Filter ab";unavailable=true;return;
            }
            // The cluster replies on 77E, but the next ISO-TP segment must
            // be requested on 714. Default 11-bit OBD flow control assumes 776.
            if(fuel && source==Fuel.DASH_VOLUME){
                if(!ok(link.send("ATFCSH714")) || !ok(link.send("ATFCSD300000")) ||
                        !ok(link.send("ATFCSM1"))){
                    source=null;fuelState="Tank · Adapter ohne Blockempfang";return;
                }
                manualFlow=true;
            }
            if(fuel)readFuel(link,now);
            if(distance && !engine && !manualFlow)readRange(link,now);
            if(temp && !engine && !manualFlow){
                String answer=link.send("22202F");
                int degrees=readByte(answer,"202F")-58;
                boolean valid=degrees>=-40 && degrees<=180;
                if(valid)oil=new Reading(degrees,now,"VW-Kombiinstrument");
                oilState="Öl "+(valid?"gelesen":missing(answer));
                oilMisses=valid?0:oilMisses+1;
                // The cluster may wake after the engine, even when this is
                // the first oil reading of a newly established connection.
                nextOil=now+(valid?4000:oilMisses<=2 && !unsupported(answer,"77E")?2000:60000);
            }
        }finally{
            // If restoration fails, reconnect with ATZ before any Mode 01 poll.
            boolean restored=!manualFlow || ok(link.send("ATFCSM0"));
            restored&=ok(link.send("ATSH7DF"));
            if(filter)restored&=ok(link.send("ATCRA"));
            if(!restored)throw new IOException("OBD-Standardadresse nicht bestätigt");
        }
    }
}
