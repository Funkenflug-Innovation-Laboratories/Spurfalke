package at.mlautner.morlidrive;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.junit.rules.TemporaryFolder;
import static org.junit.Assert.*;

public class DashcamTest {
    @Rule public TemporaryFolder tmp=new TemporaryFolder();
    @Test public void chooseOnlyRealConcurrentPairs(){
        DashCameras.Lens rear=new DashCameras.Lens("0",false,null,90);
        DashCameras.Lens front=new DashCameras.Lens("1",true,null,270);
        DashCameras.Lens extra=new DashCameras.Lens("2",false,null,90);
        List<DashCameras.Lens> cams=Arrays.asList(rear,front,extra);
        DashCameras one=new DashCameras(cams,Set.of(Set.of("0","2")));
        assertFalse(one.available(2));
        assertTrue(one.available(0));assertTrue(one.available(1));
        assertFalse(new DashCameras(cams,Collections.emptySet()).available(2));
        DashCameras two=new DashCameras(cams,Set.of(Set.of("1","2")));
        assertTrue(two.available(2));
        assertSame(extra,two.choices[2][0]);assertSame(front,two.choices[2][1]);
        assertEquals(0,rear.rotation(90));assertEquals(0,front.rotation(90));
        assertEquals(90,rear.rotation(0));assertEquals(270,front.rotation(0));
    }
    @Test public void splitOnlyAtKeyFrames(){
        assertFalse(DashRecorder.boundary(false,0,61000000));
        assertFalse(DashRecorder.boundary(true,1,60000000));
        assertTrue(DashRecorder.boundary(true,1,60000001));
    }
    @Test public void queueSurvivesRotationUntilVerifiedAndProtectKeepsStableName()throws Exception{
        DashClips files=new DashClips(tmp.newFolder());
        files.prepare();
        for(int i=1;i<=8;i++){
            File part=new File(files.root,"front-"+i+"-12345.part");
            assertTrue(part.createNewFile());files.finish(part,false,true);
        }
        files.prepare();assertEquals(8,DashBackup.queue(files).size());
        File oldest=DashBackup.queue(files).get(0);
        assertEquals("Spurfalke_1970-01-01_00-00-00_001Z_Front_12345.mp4",DashClips.name(oldest));
        File kept=files.protect(oldest);assertTrue(DashClips.pending(kept));
        assertEquals(DashClips.name(oldest),DashClips.name(kept));
        for(File f:DashBackup.queue(files))files.uploaded(f);
        assertTrue(DashBackup.queue(files).isEmpty());assertTrue(kept.exists());
        assertEquals(4,files.list().size());
    }
    @Test public void verifiedStreamRejectsChangesAndStopsWhenNetworkChanges()throws Exception{
        byte[] source=new byte[1100000];new Random(5).nextBytes(source);
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        byte[] digest=DashBackup.stream(new ByteArrayInputStream(source),out,()->{});
        DashBackup.verify(digest,new ByteArrayInputStream(out.toByteArray()),()->{});
        source[500]^=5;
        try{DashBackup.verify(digest,new ByteArrayInputStream(source),()->{});fail();}catch(IOException expected){}
        out.reset();
        try{DashBackup.stream(new ByteArrayInputStream(source),out,()->{if(out.size()>0)throw new InterruptedIOException();});fail();}
        catch(InterruptedIOException expected){assertTrue(out.size()<source.length);}
    }
    @Test public void automaticOnlyForANewVisibleTrip(){
        assertTrue(DashAuto.eligible(12,11,true,true));
        assertFalse(DashAuto.eligible(12,12,true,true));
        assertFalse(DashAuto.eligible(12,11,false,true));
        assertFalse(DashAuto.eligible(12,11,true,false));
        assertFalse(DashAuto.eligible(0,11,true,true));
    }
    @Test public void retainThreePerCameraProtectSavedFilesAndCleanIncompleteFiles()throws Exception{
        DashClips files=new DashClips(tmp.newFolder());
        files.prepare();
        File before=files.begin(true);
        assertTrue(files.list().isEmpty());
        files.prepare();assertFalse(before.exists());
        File saved=files.protect(files.finish(files.begin(false),false));
        for(int i=1;i<=5;i++){
            for(String source:new String[]{"front","back"}){
                File part=new File(files.root,source+"-"+i+"-100.part");
                assertTrue(part.createNewFile());
                files.finish(part,false);
            }
        }
        assertEquals(7,files.list().size());
        assertTrue(saved.exists());
        assertTrue(DashClips.saved(saved));
        for(File f:files.list())assertTrue(DashClips.saved(f) || DashClips.time(f)>=3);
    }
}
