package at.mlautner.morlidrive;

import java.util.*;
import org.mapsforge.core.model.*;
import org.mapsforge.core.util.MercatorProjection;
import org.mapsforge.map.controller.FrameBufferController;
import org.mapsforge.map.util.LayerUtil;
import org.junit.Test;
import static org.junit.Assert.*;

public class MapZoomTest {
    @Test public void motorwayTurnTakesPriorityOverSpeedHysteresis(){
        assertEquals(14,MapScene.stableZoom(14,130,1012));
        assertEquals(15,MapScene.stableZoom(14,130,1011));
        assertEquals(15,MapScene.stableZoom(15,130,542));
        assertEquals(16,MapScene.stableZoom(15,130,541));
        assertEquals(16,MapScene.stableZoom(16,130,550));
        assertEquals(17,MapScene.stableZoom(16,130,252));
        assertEquals(15,MapScene.stableZoom(15,55,500));
        assertEquals(16,MapScene.stableZoom(15,55,360));
    }

    @Test public void motorwayApproachIsGradual(){
        int level=14;
        List<Integer> path=new ArrayList<>();
        for(int meters=1500;meters>=0;meters-=35){
            int next=MapScene.stableZoom(level,130,meters);
            if(next!=level)path.add(next);
            level=next;
        }
        assertEquals(Arrays.asList(15,16,17),path);
        assertEquals(18,MapScene.autoLevel(25,35));
        assertEquals(14,MapScene.autoLevel(130,-1));
        assertEquals(16,MapZoom.step(17,14));
        assertEquals(15,MapZoom.step(14,17));
        assertEquals(15,MapZoom.step(15,15));
        for(boolean closer:new boolean[]{false,true}){
            double previous=MapZoom.magnification(closer,0);
            for(int i=1;i<=60;i++){
                float current=MapZoom.magnification(closer,i/60f);
                assertTrue(current>=1 && current<=2);
                assertTrue(closer?current>previous:current<previous);
                assertTrue(Math.abs(current-previous)<.025);
                previous=current;
            }
            assertEquals(closer?2:1,previous,0);
        }
    }

    @Test public void rotatedFrameFitsWithoutEviction(){
        for(int[] view:new int[][]{{1080,1800},{1080,3288},{2400,1080},{2100,1400}}){
            int w=view[0],h=view[1],tile=704;
            long memory=256L<<20;
            double factor=MapScene.frameFactor(w,h,tile,memory);
            assertTrue(factor>1.2 && factor<=1.4);
            Dimension frame=FrameBufferController.calculateFrameBufferDimension(new Dimension(w,h),factor);
            int capacity=MapScene.cacheCapacity(w,h,tile,memory);
            for(int offset=0;offset<tile;offset+=31){
                Point origin=new Point(tile*3000+offset,tile*3000+offset);
                BoundingBox box=AheadTiles.frameBounds(null,(byte)13,tile,origin,frame);
                assertTrue(LayerUtil.getTiles(box,(byte)13,tile).size()+5<=capacity);
                assertTrue(Math.abs(MercatorProjection.longitudeToPixelX(box.minLongitude,
                        MercatorProjection.getMapSize((byte)13,tile))-origin.x)<1);
            }
        }
        assertTrue(MapView.cacheBytes(1080,2400,256L<<20)>=104*256*256*4);
    }

    @Test public void zoomJobsAreBoundedAndCentreFirst(){
        LatLong p=new LatLong(47,15);
        byte z=16;
        List<Tile> jobs=AheadTiles.targets(p,z,704,2400,8);
        assertEquals(8,jobs.size());
        assertEquals(8,new HashSet<>(jobs).size());
        assertEquals(MercatorProjection.longitudeToTileX(p.longitude,z),jobs.get(0).tileX);
        assertEquals(MercatorProjection.latitudeToTileY(p.latitude,z),jobs.get(0).tileY);
        assertTrue(AheadTiles.targets(p,z,704,2400,0).isEmpty());
    }
}
