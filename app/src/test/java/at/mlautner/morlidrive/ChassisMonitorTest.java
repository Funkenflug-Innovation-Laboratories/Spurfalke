package at.mlautner.morlidrive;
import java.io.IOException;
import java.util.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class ChassisMonitorTest {
    private static final String FIRST="0FDa300000000000000";
    private static final String ALL="0FDf701000000000023";
    @Test public void twoValidMessagesRequireCounterChecksumAndCorrectBus(){
        assertEquals(35,ChassisMonitor.decode(FIRST+"\r"+ALL+"\rSTOPPED"));
        assertEquals(0,ChassisMonitor.decode(FIRST+"\n0FDa901000000000000"));
        assertEquals(ChassisMonitor.ESP,ChassisMonitor.decode("0FD930f000000000020\r"+FIRST));
        assertEquals(ChassisMonitor.TC,ChassisMonitor.decode(FIRST+"\r0FD5401000000000002"));
        assertEquals(ChassisMonitor.ABS,ChassisMonitor.decode(FIRST+"\r0FD4001000000000001"));
        for(String invalid:new String[]{FIRST,ALL,"NO DATA","5902FF","",FIRST+"\r"+ALL.replace("0FD","0FE"),
                FIRST+"\r"+FIRST,FIRST+"\r"+ALL.replace("23","22"),FIRST+"\r0FD3802000000000023"})
            assertEquals(-1,ChassisMonitor.decode(invalid));
    }
    @Test public void restoreAllFiltersOnErrorAndRejectMissingData()throws Exception{
        List<String> commands=new ArrayList<>();
        Awd.Link link=cmd->{commands.add(cmd);return "OK";};
        assertThrows(IOException.class,()->ChassisMonitor.observe(link,()->{throw new IOException();}));
        assertEquals(Arrays.asList("ATH1","ATCAF0","ATCRA0FD","ATCRA","ATCAF1","ATH0"),commands);
        assertEquals(-1,ChassisMonitor.observe(cmd->cmd.equals("ATCRA0FD")?"?":"OK",()->{throw new AssertionError();}));
        assertThrows(IOException.class,()->ChassisMonitor.observe(cmd->cmd.equals("ATH0")?"?":"OK",()->FIRST+"\r"+ALL));
        for(String value:new String[]{"622BE765","622BE7FF","622BE600","7F2231","NO DATA"})
            assertEquals(-1,Awd.modulation(cmd->cmd.startsWith("AT")?"OK":value));
        assertEquals(63,Awd.modulation(cmd->cmd.startsWith("AT")?"OK":"622BE73F"));
        assertEquals(0,Awd.modulation(cmd->cmd.startsWith("AT")?"OK":"622BE700"));
    }
    @Test public void oldSamplesAndOtherCarsCannotLightIndicators(){
        ChassisMonitor.Sample s=new ChassisMonitor.Sample(7,1500,35);
        assertEquals(-1,s.fresh(7,1499));
        assertEquals(35,s.fresh(7,4500));
        assertEquals(-1,s.fresh(7,4501));
        assertEquals(-1,s.fresh(8,1501));
    }
}
