package at.mlautner.morlidrive;

import android.hardware.camera2.*;
import android.hardware.camera2.params.StreamConfigurationMap;
import android.media.MediaCodec;
import android.os.Build;
import android.util.Size;
import java.util.*;

final class DashCameras {
    static final int REAR=0,FRONT=1,BOTH=2;
    static final String[] LABEL={"Rückkamera","Frontkamera","Beide"};
    static final class Lens {
        final String id;
        final boolean front;
        final Size size;
        final int sensor;
        Lens(String id,boolean front,Size size,int sensor){
            this.id=id;this.front=front;this.size=size;this.sensor=sensor;
        }
        int rotation(int display){return (sensor+(front?display:-display)+360)%360;}
    }
    final Lens[][] choices=new Lens[3][];
    boolean available(int mode){return mode>=0 && mode<choices.length && choices[mode]!=null;}
    int first(){return available(REAR)?REAR:available(FRONT)?FRONT:-1;}
    DashCameras(List<Lens> lenses,Set<Set<String>> allowed){
        for(Lens lens:lenses){
            int mode=lens.front?FRONT:REAR;
            if(choices[mode]==null)choices[mode]=new Lens[]{lens};
        }
        for(Set<String> ids:allowed){
            Lens back=null,front=null;
            for(Lens lens:lenses)if(ids.contains(lens.id)){
                if(lens.front && front==null)front=lens;
                if(!lens.front && back==null)back=lens;
            }
            if(back!=null && front!=null){choices[BOTH]=new Lens[]{back,front};break;}
        }
    }
    static DashCameras find(CameraManager manager){
        List<Lens> lenses=new ArrayList<>();
        Set<Set<String>> allowed=Collections.emptySet();
        try{
            for(String id:manager.getCameraIdList()){
                CameraCharacteristics c=manager.getCameraCharacteristics(id);
                Integer facing=c.get(CameraCharacteristics.LENS_FACING),sensor=c.get(CameraCharacteristics.SENSOR_ORIENTATION);
                StreamConfigurationMap map=c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP);
                if(facing==null || sensor==null || map==null || facing==CameraCharacteristics.LENS_FACING_EXTERNAL)continue;
                Size[] options=map.getOutputSizes(MediaCodec.class);
                if(options==null)continue;
                Size best=null;
                for(Size s:options){
                    int w=s.getWidth(),h=s.getHeight();
                    if(w>1280 || h>720 || w<640 || h<360 || w%2!=0 || h%2!=0)continue;
                    if(best==null || w*h>best.getWidth()*best.getHeight())best=s;
                }
                if(best!=null)lenses.add(new Lens(id,facing==CameraCharacteristics.LENS_FACING_FRONT,best,sensor));
            }
            if(Build.VERSION.SDK_INT>=30)allowed=manager.getConcurrentCameraIds();
        }catch(CameraAccessException | RuntimeException unavailable){/* Show only verified choices. */}
        return new DashCameras(lenses,allowed);
    }
}
