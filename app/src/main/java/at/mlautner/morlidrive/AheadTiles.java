package at.mlautner.morlidrive;

import org.mapsforge.map.layer.renderer.*;
import org.mapsforge.map.layer.cache.InMemoryTileCache;
import org.mapsforge.map.android.graphics.AndroidGraphicFactory;
import org.mapsforge.map.android.view.MapView;
import org.mapsforge.core.model.*;
import org.mapsforge.core.util.MercatorProjection;
import org.mapsforge.core.util.Parameters;
import java.util.ArrayList;
import java.util.Comparator;

final class AheadTiles extends TileRendererLayer {
    private long next;
    private volatile int frameTiles;
    AheadTiles(MapView map,org.mapsforge.map.datastore.MapDataStore data){
        super(new InMemoryTileCache(48),data,map.getModel().mapViewPosition,AndroidGraphicFactory.INSTANCE);
    }

    // Mapsforge rotates the finished square bitmap with a matrix. Rotating its
    // bounding box again requests up to twice as many tiles, most off-canvas.
    static BoundingBox frameBounds(BoundingBox fallback,byte zoom,int tile,Point origin,Dimension size){
        if(!Parameters.ROTATION_MATRIX || !Parameters.SQUARE_FRAME_BUFFER || size.width!=size.height)return fallback;
        long world=MercatorProjection.getMapSize(zoom,tile);
        double left=Math.max(0,origin.x+.5),top=Math.max(0,origin.y+.5);
        double right=Math.min(world,origin.x+size.width-.5),bottom=Math.min(world,origin.y+size.height-.5);
        if(left>=right || top>=bottom)return fallback;
        return new BoundingBox(MercatorProjection.pixelYToLatitude(bottom,world),
                MercatorProjection.pixelXToLongitude(left,world),
                MercatorProjection.pixelYToLatitude(top,world),
                MercatorProjection.pixelXToLongitude(right,world));
    }

    @Override public void draw(BoundingBox bounds,byte zoom,org.mapsforge.core.graphics.Canvas graphics,
                               Point origin,Rotation rotation){
        int tile=displayModel.getTileSize();
        BoundingBox frame=frameBounds(bounds,zoom,tile,origin,graphics.getDimension());
        int cols=MercatorProjection.longitudeToTileX(frame.maxLongitude,zoom)-
                MercatorProjection.longitudeToTileX(frame.minLongitude,zoom)+1;
        int rows=MercatorProjection.latitudeToTileY(frame.minLatitude,zoom)-
                MercatorProjection.latitudeToTileY(frame.maxLatitude,zoom)+1;
        frameTiles=cols*rows;
        super.draw(frame,zoom,graphics,origin,rotation);
    }

    // Prepare the next zoom around the accepted position, centre first, using
    // only cache space left over after the current frame. No network requests.
    static ArrayList<Tile> targets(LatLong point,byte zoom,int tile,double diameter,int room){
        ArrayList<Tile> tiles=new ArrayList<>();
        if(room<=0 || diameter<=0)return tiles;
        long world=MercatorProjection.getMapSize(zoom,tile);
        double cx=MercatorProjection.longitudeToPixelX(point.longitude,world)/tile;
        double cy=MercatorProjection.latitudeToPixelY(point.latitude,world)/tile;
        double radius=Math.min(4,diameter/(2*tile));
        int last=(1<<zoom)-1;
        for(int x=Math.max(0,(int)Math.floor(cx-radius));x<=Math.min(last,cx+radius);x++)
            for(int y=Math.max(0,(int)Math.floor(cy-radius));y<=Math.min(last,cy+radius);y++)
                tiles.add(new Tile(x,y,zoom,tile));
        tiles.sort(Comparator.comparingDouble(t->Math.hypot(t.tileX+.5-cx,t.tileY+.5-cy)));
        if(tiles.size()>room)tiles.subList(room,tiles.size()).clear();
        return tiles;
    }

    boolean prepare(MapView map,LatLong point,int level){
        if(jobQueue==null || getRenderThemeFuture()==null || frameTiles==0)return false;
        int room=Math.min(36,tileCache.getCapacity()-frameTiles-2);
        if(room<=0)return true;
        int tile=map.getModel().displayModel.getTileSize();
        double diameter=Math.hypot(map.getWidth(),map.getHeight());
        int missing=0,added=0;
        for(Tile t:targets(point,(byte)level,tile,diameter,room)){
            RendererJob job=createJob(t);
            if(tileCache.containsKey(job))continue;
            missing++;
            if(jobQueue.size()<8 && added<6){jobQueue.add(job);added++;}
        }
        if(added>0)jobQueue.notifyWorkers();
        return missing==0;
    }

    void ahead(MapView map,LatLong p,double angle,double speed,long now){
        if(now<next || !Double.isFinite(angle) || speed<12 || jobQueue==null ||
                jobQueue.size()>2 || getRenderThemeFuture()==null || frameTiles==0 ||
                tileCache.getCapacity()-frameTiles<5)return;
        next=now+1200;
        int tile=map.getModel().displayModel.getTileSize();
        byte z=map.getModel().mapViewPosition.getZoomLevel();
        if(z<12 || z>20)return;
        long world=MercatorProjection.getMapSize(z,tile);
        Dimension frame=map.getFrameBuffer().getDimension();
        if(frame==null)return;
        double a=Math.toRadians(angle);
        double d=(frame.width*.5+tile*.5)/Math.max(Math.abs(Math.cos(a)),Math.abs(Math.sin(a)));
        double x=MercatorProjection.longitudeToPixelX(p.longitude,world)+d*Math.sin(a);
        double y=MercatorProjection.latitudeToPixelY(p.latitude,world)-d*Math.cos(a);
        int radius=speed>=50?2:1;
        for(int i=-radius;i<=radius;i++){
            int tx=(int)Math.floor(x/tile+i*Math.cos(a)),ty=(int)Math.floor(y/tile+i*Math.sin(a));
            if(tx<0||ty<0||tx>=1<<z||ty>=1<<z)continue;
            RendererJob job=createJob(new Tile(tx,ty,z,tile));
            if(!tileCache.containsKey(job))jobQueue.add(job);
        }
        jobQueue.notifyWorkers();
    }
}
