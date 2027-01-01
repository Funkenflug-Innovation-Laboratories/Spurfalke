package at.mlautner.morlidrive;
import java.util.*;
import java.io.IOException;

public class AwdTest {
    static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    public static void main(String[] args) throws Exception {
        check(Awd.codes("59 02 FF",true).contains("Keine Codes"));
        for(String bad:new String[]{"NO DATA","7F 19 31","590200","5902FF51","00B\r0:5902FF511112\r2:5500000011","5902FF\rSTOPPED"})
            check(!Awd.codes(bad,true).contains("Keine Codes"));
        String codes=Awd.codes("00B\r0:5902FF511204\r1:01C1140008",true);
        check(codes.contains("C1112 04") && codes.contains("Pumpe") && codes.contains("U0114 00"));
        List<String> sent=new ArrayList<>();
        Awd.Link adapter=c->{
            sent.add(c);
            if(c.equals("ATDPN"))return "A6";
            if(c.startsWith("AT"))return "OK";
            if(c.equals("1902FF"))return "5902FF";
            if(c.equals("222BE6"))return "622BE607D0";
            if(c.equals("221800"))return "6218000230";
            if(c.equals("221801"))return "621800FFFF";
            check(c.startsWith("22"));
            return "NO DATA";
        };
        String result=Awd.scan(adapter,true);
        check(result.contains("2,000 A") && result.contains("56,0 km/h") && result.contains("Vorne rechts  —"));
        check(Collections.frequency(sent,"1902FF")==2);
        check(sent.subList(sent.size()-3,sent.size()).equals(Arrays.asList("ATFCSM0","ATSH7DF","ATCRA")));
        check(Awd.scan(c->"A7",true).contains("Kein"));
        sent.clear();
        Awd.scan(c->c.equals("ATCRA779")?"?":adapter.send(c),false);
        check(!sent.contains("222BE6") && sent.contains("ATSH7DF"));
        try {
            Awd.scan(c->c.equals("ATCRA")?"?":adapter.send(c),false);
            throw new AssertionError();
        } catch(IOException expected) {check(expected.getMessage().contains("Filter"));}
    }
}
