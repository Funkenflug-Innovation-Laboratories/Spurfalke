package at.mlautner.morlidrive;

import java.time.*;
import java.util.*;
import java.util.function.BooleanSupplier;
import java.util.regex.*;
import org.json.*;

/** Paperless is read-only. Cache only the figures needed for the price history. */
final class FuelArchive {
    static final int UNKNOWN=0,DIESEL=1,PETROL=2,S95=3,S98=4,S100=5,REGULAR=6,PLUS=7,HEATING=8,OTHER=9;
    static final String[] NAMES={"Unklar","Diesel gesamt","Benzin gesamt","Super 95","Super Plus 98","Super 100","Diesel","Diesel Plus","Heizöl","Kein Tankbon"};
    static final int[] GRADES={S95,S98,S100,REGULAR,PLUS,HEATING};
    private static final Pattern PREMIUM=Pattern.compile("(?iu)\\bd[i1]es[e3]l[ -]*(?:plu[s5]|premium)\\b|\\bdiesel\\s*\\+");
    private static final Pattern OIL=Pattern.compile("(?iu)\\bheiz[ -]?(?:öl|oel|ol)\\b|\\bHEL\\s+(?:extra|schwefelarm)");
    private static final Pattern OCTANE=Pattern.compile("(?iu)\\b(?:super(?:[ -]*plus)?|bleifrei|ro[nz]|eurosuper|benzin)[ -]*(95|98|100)\\b");
    private static final Pattern STATION=Pattern.compile("(?iu)\\b(?:tankstelle[n]?|tankbeleg|tankrechnung|tankbon|tanken|zapfsäule|zapfpunkt|tankautomat|tankquittung|dieselkraftstoff)\\b");
    private static final Pattern DIESEL_WORD=Pattern.compile("(?iu)\\b(?:(?:premium|super|bio|turbo|power|ultimate|maxxmotion|v-power)[ -]*)?d[i1]es[e3]l(?:kraftstoff|fuel|[ -]?b[07])?\\b|\\b(?:b7|b10|hvo100|dk)\\b");
    private static final Pattern PETROL_WORD=Pattern.compile("(?iu)\\b(?:benzin|bleifrei|e[ -]?(?:5|10)|super(?:[ -]?(?:plus|95|98|100))?|eurosuper|ottokraftstoff|ro[nz][ -]?(?:95|98|100))\\b(?![ -]*diesel)");
    private static final Pattern PER_LITRE=Pattern.compile("(?iu)(?:^|\\s)([0-9][.,][0-9]{3})\\s*(?:eur|€)?\\s*/\\s*(?:l|lt|ltr|liter)\\b");
    private static final Pattern PUMP=Pattern.compile("(?iu)(?<![\\d.,])(\\d{1,3}[,.]\\d{1,3})\\s*(?:liter|ltr\\.?|lt\\.?|l)\\s*(?:x|×|\\*|à|a|@|zu|je)\\s*(?:eur|€)?\\s*([0-9][.,]\\d{2,3})(?!\\d)");
    static int kind(String text){
        boolean plus=PREMIUM.matcher(text).find(),d=plus || DIESEL_WORD.matcher(text).find(),p=PETROL_WORD.matcher(text).find();
        if(OIL.matcher(text).find())return d || p?UNKNOWN:HEATING;
        if(d && p)return UNKNOWN;
        if(d)return plus?PLUS:REGULAR;
        Matcher m=OCTANE.matcher(text);
        int grade=UNKNOWN;
        while(m.find()){
            int next=m.group(1).equals("95")?S95:m.group(1).equals("98")?S98:S100;
            if(grade!=0 && grade!=next)return UNKNOWN;
            grade=next;
        }
        return grade!=0?grade:p?PETROL:UNKNOWN;
    }
    static int family(int type){
        return type==REGULAR || type==PLUS?DIESEL:type>=S95 && type<=S100?PETROL:type;
    }
    static boolean matches(int filter,int grade){
        return filter==grade || (filter==DIESEL || filter==PETROL) && filter==family(grade);
    }
    static boolean compatible(int a,int b){return a==0 || b==0 || family(a)==family(b);}
    static double decimal(String s){return Double.parseDouble(s.replace(',','.'));}
    static long day(String iso){
        try{return LocalDate.parse(iso.substring(0,10)).atTime(12,0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli();}
        catch(RuntimeException invalid){return 0;}
    }
    static JSONObject parse(JSONObject doc)throws JSONException{
        String raw=doc.optString("content","").replace('\u00a0',' ').replace('\u202f',' ');
        int fuel=kind(doc.optString("title","")+"\n"+raw);
        JSONObject row=new JSONObject().put("id",doc.getLong("id")).put("type",fuel)
                .put("time",day(doc.optString("created","")));
        ReceiptParser.Result r=ReceiptParser.parse(raw);
        if(r.ambiguous || r.mismatch())return row;
        Set<Double> amounts=new HashSet<>(),prices=new HashSet<>();
        if(r.liters!=null)amounts.add(r.liters);
        if(r.price!=null)prices.add(r.price);
        Matcher pair=PUMP.matcher(raw);
        while(pair.find()){amounts.add(decimal(pair.group(1)));prices.add(decimal(pair.group(2)));}
        Matcher unit=PER_LITRE.matcher(raw);
        while(unit.find())prices.add(decimal(unit.group(1)));
        if(amounts.size()!=1 || prices.size()!=1)return row;
        double l=amounts.iterator().next(),p=prices.iterator().next();
        double total=r.total==null?Math.round(l*p*100)/100.0:r.total;
        if(l>=1 && l<=(fuel==HEATING?50000:300) && p>=.5 && p<=4 && Math.abs(total-l*p)<=.031 &&
                row.optLong("time")>0 && row.optLong("time")<LocalDate.now().plusDays(1).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli())
            row.put("liters",l).put("price",p).put("total",total);
        return row;
    }
    static String key(Store db){
        return PaperJob.cache(db,"prices")+"_"+db.get("fuel_query","tag:Tankbeleg");
    }
    static JSONObject load(Store db){
        try{return new JSONObject(db.get(key(db),"{}"));}
        catch(JSONException e){return new JSONObject();}
    }
    static JSONObject edits(Store db){
        try{return new JSONObject(db.get(key(db)+"_review","{}"));}
        catch(JSONException e){return new JSONObject();}
    }
    static void confirm(Store db,long id,int type,double litres,double total)throws JSONException{
        confirm(db,id,type,litres,total,0);
    }
    static void confirm(Store db,long id,int type,double litres,double total,long time)throws JSONException{
        if(id<=0 || type<1 || type>OTHER || type!=OTHER && !(litres>0 && litres<=(type==HEATING?50000:300) && total>0
                && total/litres>=.5 && total/litres<=4))throw new IllegalArgumentException();
        JSONObject data=edits(db);
        JSONObject entry=new JSONObject().put("type",type);
        if(type!=OTHER)entry.put("liters",litres).put("total",total);
        if(time>0)entry.put("time",time);
        data.put(""+id,entry);
        db.set(key(db)+"_review",data.toString());
    }
    static void refine(Store db,int exact)throws JSONException{
        if(exact<3 || exact>PLUS)throw new IllegalArgumentException();
        JSONObject data=edits(db);
        for(Iterator<String> it=data.keys();it.hasNext();){
            JSONObject row=data.getJSONObject(it.next());
            if(row.optInt("type")==family(exact))row.put("type",exact);
        }
        db.set(key(db)+"_review",data.toString());
    }
    static JSONArray oil(Store db){
        try{return new JSONArray(db.get(Cockpit97.key(db,"heating"),"[]"));}
        catch(JSONException e){return new JSONArray();}
    }
    static void heating(Store db,long time,double litres,double total)throws JSONException{
        JSONArray items=oil(db);
        items.put(new JSONObject().put("time",time).put("type",HEATING).put("liters",litres)
                .put("total",total).put("price",total/litres).put("id",-items.length()-1));
        db.set(Cockpit97.key(db,"heating"),items.toString());
    }
    static int selection(Store db){return Cockpit97.idx(db,"fuelClass",0);}
    static void select(Store db,int kind){
        if(kind<0 || kind>PLUS)throw new IllegalArgumentException();
        db.set(Cockpit97.key(db,"fuelClass"),""+kind);
    }
    interface Pages {JSONObject get(String query,int page)throws Exception;}
    static final class ReadFailure extends java.io.IOException {
        final int search,page;
        ReadFailure(int search,int page,Exception cause){
            super(cause);this.search=search;this.page=page;
        }
        String hint(){
            String reason="Serverantwort prüfen";
            Throwable e=getCause();
            if(e instanceof java.net.UnknownHostException)reason="Servername nicht erreichbar";
            else if(e instanceof java.net.SocketTimeoutException)reason="Zeitüberschreitung";
            else if(e instanceof javax.net.ssl.SSLException)reason="TLS-Verbindung fehlgeschlagen";
            else if(e instanceof java.net.SocketException)reason="Netzwerkverbindung fehlgeschlagen";
            else if(e instanceof JSONException)reason="Antwort unvollständig";
            else if(String.valueOf(e.getMessage()).matches("HTTP [0-9]{3}"))reason=e.getMessage();
            return new String[]{"Tankbelegfilter","Kraftstoffsuche","Tankstellensuche"}[search]+
                    " · Seite "+page+" · "+reason;
        }
    }
    static JSONObject requestPage(Pages api,String query,int page,int search,BooleanSupplier active)throws Exception{
        for(int attempt=0;;attempt++){
            try{return api.get(query,page);}
            catch(Exception e){
                String message=String.valueOf(e.getMessage());
                if(attempt>=2 || !(e instanceof java.io.IOException) || e instanceof javax.net.ssl.SSLHandshakeException
                        || message.matches("HTTP 4[0-9]{2}") || !active.getAsBoolean())
                    throw new ReadFailure(search,page,e);
                Thread.sleep(800L*(attempt+1));
                if(!active.getAsBoolean())throw new InterruptedException();
            }
        }
    }
    static void fetch(Store db,String url,String token,BooleanSupplier active)throws Exception{
        if(url.isEmpty() || token.isEmpty() || !url.equals(PaperJob.base(db)))throw new IllegalStateException();
        collect(db,(query,page)->new JSONObject(HomeLabApi.request(HomeLabApi.base(url)+
                "/api/documents/?query="+HomeLabApi.enc(query)+
                "&fields=id,created,title,tags,content&ordering=-created,-id&page_size=20&page="+page,token,null)),active);
    }
    static void collect(Store db,Pages api,BooleanSupplier active)throws Exception{
        FuelTags tags=new FuelTags(db);
        String cache=key(db),filter=db.get("fuel_query","tag:Tankbeleg");
        HashSet<Long> seen=new HashSet<>();
        JSONArray entries=new JSONArray();
        // Search the fuel tag, then older receipts identified by their product line.
        String[] queries={filter,"diesel OR dieselplus OR benzin OR eurosuper OR super95 OR super98 OR super100 OR e10 OR bleifrei OR heizöl OR heizoel",
                "tankstelle OR tankstellen OR tankbeleg OR tankrechnung OR tankbon OR tanken OR zapfsäule OR tankautomat OR tankquittung"};
        for(int search=0;search<queries.length;search++){
            String q=queries[search];
            HashSet<Long> pageIds=new HashSet<>();
            for(int page=1;;page++){
                if(!active.getAsBoolean() || !cache.equals(key(db)))return;
                JSONObject response=requestPage(api,q,page,search,active);
                JSONArray docs=response.getJSONArray("results");
                int added=0;
                for(int i=0;i<docs.length();i++){
                    JSONObject doc=docs.getJSONObject(i);
                    long id=doc.getLong("id");
                    if(id<=0 || !pageIds.add(id))continue;
                    added++;
                    if(!seen.add(id))continue;
                    if(doc.optJSONArray("tags")==null || tags.foreign(doc))continue;
                    JSONObject row=parse(doc);
                    if(!q.equals(filter) && !row.has("liters") && row.optInt("type")!=HEATING && !STATION.matcher(
                            doc.optString("title","")+"\n"+doc.optString("content","")).find())continue;
                    entries.put(row);
                }
                if(response.isNull("next") || response.optString("next").isEmpty())break;
                if(docs.length()==0 || page>=500 || added==0)throw new java.io.IOException();
            }
        }
        // Replace a complete snapshot atomically. An aborted refresh leaves the previous one intact.
        if(active.getAsBoolean() && cache.equals(key(db))){
            JSONObject data=new JSONObject().put("rows",entries).put("stamp",System.currentTimeMillis());
            db.set(cache,data.toString());
        }
    }
}
