package at.mlautner.morlidrive;

import java.io.IOException;
import java.util.Locale;

/** Read-only MQB diagnostic requests. Runs only on the existing OBD socket thread. */
final class Awd {
    interface Link { String send(String command) throws IOException; }

    static String scan(Link link, boolean faults) throws IOException {
        if (!link.send("ATDPN").trim().matches("(?i)A?6"))
            return "Kein 11-Bit-CAN mit 500 kbit/s erkannt. Zündung und Verbindung prüfen.";
        StringBuilder out = new StringBuilder();
        try {
            if (!setup(link, "70F", "779")) return "Adapter unterstützt die Allradabfrage nicht.";
            if (faults) {
                out.append("22 · Allrad\n").append(codes(link.send("1902FF"), true)).append("\n\n");
            }
            // Candidate VAG identifiers. Never infer torque transfer from PWM or wheel speeds.
            out.append("J492 · vorläufige Zuordnung\n");
            out.append("Strom  ").append(read(link,"2BE6",2,1000,65,"A")).append('\n');
            out.append("Ansteuerung  ").append(read(link,"2BE7",1,1,100,"%")).append('\n');
            out.append("Spannung  ").append(read(link,"2BE9",1,10,25.5,"V")).append("\n\n");
            if (!setup(link,"713","77D")) return out+"ABS-Abfrage vom Adapter abgelehnt.";
            if (faults) out.append("03 · ABS\n").append(codes(link.send("1902FF"),false)).append("\n\n");
            out.append("Räder · nacheinander gemessen\n");
            String[] wheels={"Vorne links","Vorne rechts","Hinten links","Hinten rechts"};
            for (int i=0;i<4;i++) out.append(wheels[i]).append("  ")
                    .append(read(link,"180"+i,2,10,350,"km/h")).append('\n');
            return out.toString();
        } finally {
            restore(link);
        }
    }
    private static void restore(Link link) throws IOException {
        boolean restored=ok(link,"ATFCSM0");
        restored &= ok(link,"ATSH7DF");
        restored &= ok(link,"ATCRA");
        if (!restored) throw new IOException("OBD-Filter konnte nicht zurückgesetzt werden");
    }

    static int modulation(Link link) throws IOException {
        try {
            if(!setup(link,"70F","779"))return -1;
            String data=payload(link.send("222BE7"));
            if(data.length()!=8 || !data.startsWith("622BE7"))return -1;
            int pwm=Integer.parseInt(data.substring(6),16);
            return pwm<=100?pwm:-1;
        } finally {restore(link);}
    }

    private static boolean setup(Link link,String tx,String rx) throws IOException {
        return ok(link,"ATSH"+tx) && ok(link,"ATCRA"+rx) && ok(link,"ATFCSH"+tx)
                && ok(link,"ATFCSD300000") && ok(link,"ATFCSM1");
    }

    private static boolean ok(Link link,String cmd) throws IOException {
        return "OK".equalsIgnoreCase(link.send(cmd).trim());
    }

    // ATH0 / CAF1: either a single response or a hexadecimal byte count and indexed rows.
    static String payload(String reply) {
        String[] lines=reply.toUpperCase(Locale.ROOT).replaceAll("[ \\t]","").trim().split("[\\r\\n]+");
        if (lines.length==1 && lines[0].matches("(?:[0-9A-F]{2}){1,7}")) return lines[0];
        if (lines.length<3 || !lines[0].matches("[0-9A-F]{3}")) return "";
        int bytes=Integer.parseInt(lines[0],16);
        if (bytes<=7) return "";
        StringBuilder data=new StringBuilder();
        for (int i=1;i<lines.length;i++) {
            String prefix="0123456789ABCDEF".charAt((i-1)%16)+":";
            if (!lines[i].startsWith(prefix)) return "";
            String body=lines[i].substring(2);
            int expected=Math.min(i==1?12:14,bytes*2-data.length());
            if (expected<=0 || body.length()!=expected || !body.matches("[0-9A-F]+")) return "";
            data.append(body);
        }
        return data.length()==bytes*2 ? data.toString() : "";
    }

    private static String read(Link link,String id,int size,int divisor,double max,String unit) throws IOException {
        String data=payload(link.send("22"+id));
        if (!data.startsWith("62"+id) || data.length()!=6+size*2) return "—";
        int raw=Integer.parseInt(data.substring(6),16);
        double value=(double)raw/divisor;
        if (raw==(size==1?255:65535) || value>max) return "—";
        return String.format(Locale.GERMANY,divisor==1000?"%.3f %s":divisor==10?"%.1f %s":"%.0f %s",value,unit);
    }

    static String codes(String reply,boolean awd) {
        String data=payload(reply);
        if (data.matches("7F19[0-9A-F]{2}")) return "Keine Auswertung · UDS-Antwort "+data;
        if (!data.startsWith("5902") || data.length()<6 || (data.length()-6)%8!=0 || data.startsWith("590200"))
            return "Keine eindeutige Antwort · Fehlerspeicher unbekannt";
        if (data.length()==6) return "Keine Codes gemeldet · Funktion nicht geprüft";
        StringBuilder out=new StringBuilder();
        for (int i=6;i<data.length();i+=8) {
            int number=Integer.parseInt(data.substring(i,i+4),16);
            String code="PCBU".charAt(number>>14)+String.format(Locale.ROOT,"%04X",number&16383);
            String status=data.substring(i+6,i+8);
            if (out.length()>0) out.append('\n');
            out.append(code).append(' ').append(data,i+4,i+6).append(" · Status ").append(status);
            if ((Integer.parseInt(status,16)&1)!=0) out.append(" · aktuell gemeldet");
            if (awd && code.equals("C1112")) out.append("\nPumpe der Allradkupplung · Stromversorgung und Pumpe prüfen lassen");
            if (code.equals("U0114")) out.append("\nKommunikation mit dem Allradsteuergerät gestört");
        }
        return out.toString();
    }
}
