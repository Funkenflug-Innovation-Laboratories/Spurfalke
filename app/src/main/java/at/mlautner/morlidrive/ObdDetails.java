package at.mlautner.morlidrive;

import java.util.Locale;

/** Multi-value Mode 01 replies. Keep individual fields out of the scalar PID columns. */
final class ObdDetails {
    private static final int[] CHANNELS={0x8B,0x78,0x79,0x77,0x67,0x13,0x41,0x4F};

    static String describe(ObdClient.Snapshot data){
        if(data==null)return "";
        StringBuilder text=new StringBuilder();
        for(int p:CHANNELS){
            if(!data.fresh(p))continue;
            String hex=data.raw.get(p);
            if(hex==null)continue;
            String line=detail(p,hex);
            if(!line.isEmpty()){
                if(text.length()>0)text.append('\n');
                text.append(line);
            }
        }
        return text.toString();
    }

    private static int octet(String hex,int i){
        return Integer.parseInt(hex.substring(i*2,i*2+2),16);
    }

    static String detail(int p,String hex){
        if(hex==null || hex.length()<2 || !hex.matches("[0-9A-F]+"))return "";
        int flags=octet(hex,0);
        switch(p){
            case 0x13:
                return hex.length()==2?"Lambdasonden · "+Integer.bitCount(flags)+" gemeldet":"";
            case 0x41:
                if(hex.length()!=8)return "";
                int enabled=Integer.bitCount(octet(hex,1)&7)+Integer.bitCount(octet(hex,2));
                return "OBD-Prüfungen · "+enabled+" aktiviert";
            case 0x4F:
                return hex.length()==8?"Lambda-Messbereich · 0 bis "+(flags==0?2:flags):"";
            case 0x8B:
                if(!complete(hex,7) || (flags&1)==0)return "";
                return "Partikelfilter · Regeneration "+((octet(hex,1)&1)!=0?"aktiv":"inaktiv");
            case 0x67:case 0x77:case 0x78:case 0x79:
                boolean exhaust=p==0x78 || p==0x79;
                int sensors=p==0x67?2:4;
                if(!complete(hex,1+sensors*(exhaust?2:1)))return "";
                StringBuilder rows=new StringBuilder();
                for(int i=0;i<sensors;i++){
                    if((flags&(1<<i))==0)continue;
                    int raw=exhaust?octet(hex,1+2*i)*256+octet(hex,2+2*i):octet(hex,1+i);
                    if(raw==(exhaust?65535:255))continue;
                    if(rows.length()>0)rows.append('\n');
                    if(exhaust)rows.append("Abgas B").append(p==0x78?1:2).append(" S").append(i+1)
                            .append(String.format(Locale.GERMANY," · %.1f °C",raw/10.0-40));
                    else{
                        if(p==0x67)rows.append("Kühlmittel S").append(i+1);
                        else rows.append("Ladeluftkühler B").append(i/2+1).append(" S").append(i%2+1);
                        rows.append(" · ").append(raw-40).append(" °C");
                    }
                }
                return rows.toString();
            default:return "";
        }
    }

    // Some adapters retain the final ISO-TP padding (6+7 bytes including 41 PID).
    private static boolean complete(String hex,int bytes){
        if(hex.length()==2*bytes)return true;
        if(bytes<=5 || hex.length()!=22)return false;
        String pad=hex.substring(2*bytes);
        return pad.matches("(AA)+|(00)+|(55)+");
    }
}
