package at.mlautner.morlidrive;

import java.util.ArrayList;
import org.mapsforge.core.graphics.Paint;
import org.mapsforge.core.model.LatLong;
import org.mapsforge.map.android.graphics.AndroidGraphicFactory;
import org.mapsforge.map.android.view.MapView;
import org.mapsforge.map.layer.GroupLayer;
import org.mapsforge.map.layer.overlay.Polyline;

/** One incremental GPS trace per map. The planned route is drawn above it. */
final class TrailLayer {
    static final int COLOR=0xffc239dc,EDGE=0xff471655;
    final GroupLayer paths=new GroupLayer();
    private final MapView map;
    private final Paint stroke,outline;
    private Polyline line,border;
    private long revision=-1;
    private int consumed;
    TrailLayer(MapView map){
        this.map=map;
        float dp=map.getResources().getDisplayMetrics().density;
        stroke=RouteOverlay.stroke(COLOR,4*dp);
        outline=RouteOverlay.stroke(EDGE,6*dp);
        map.getLayerManager().getLayers().add(paths);
    }
    private Polyline path(Paint pen){
        Polyline line=new Polyline(pen,AndroidGraphicFactory.INSTANCE);
        line.setDisplayModel(map.getModel().displayModel);
        paths.layers.add(line);
        return line;
    }
    void update(){
        boolean visible=NavTools.showTrail(map.getContext());
        if(paths.isVisible()!=visible)paths.setVisible(visible);
        TripTrail trail=DriveService.trail;
        if(!visible || revision==trail.revision() && consumed==trail.size())return;
        synchronized(paths){
            if(revision!=trail.revision()){
                paths.layers.clear();
                line=border=null;
                revision=trail.revision();
                consumed=0;
            }
            while(consumed<trail.size()){
                if(trail.startsSegment(consumed)){
                    border=path(outline);
                    line=path(stroke);
                }
                ArrayList<LatLong> batch=new ArrayList<>();
                do{
                    TripEngine.Fix p=trail.get(consumed++);
                    batch.add(new LatLong(p.lat,p.lon));
                }while(consumed<trail.size() && !trail.startsSegment(consumed));
                border.addPoints(batch);
                line.addPoints(batch);
            }
        }
        paths.requestRedraw();
    }
}
