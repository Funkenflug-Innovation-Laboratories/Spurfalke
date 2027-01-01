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
