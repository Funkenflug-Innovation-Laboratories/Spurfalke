package at.mlautner.morlidrive;

import java.io.*;
import java.util.*;

/** Private rolling storage. Only successfully closed MP4s appear in the library. */
final class DashClips {
    static final int LIMIT=3;
    final File root;
    private final android.content.Context app;
    DashClips(File dir){this(dir,null);}
    DashClips(File dir,android.content.Context app){root=new File(dir,"dashcam");this.app=app;}
    // Do not count reclaimable cache as space for continuous recording.
    @android.annotation.SuppressLint("UsableSpace")
    boolean space(){return root.getUsableSpace()>180L*1024*1024;}
    void prepare()throws IOException{
        if(!root.isDirectory() && !root.mkdirs())throw new IOException("Speicher nicht verfügbar");
        File[] files=root.listFiles();
        if(files!=null)for(File f:files)if(f.getName().endsWith(".part"))f.delete();
        if(!space())throw new IOException("Speicher knapp");
    }
    static boolean saved(File file){return file.getName().endsWith("-saved.mp4");}
    static boolean front(File file){return file.getName().startsWith("front-");}
    static long time(File file){return Long.parseLong(file.getName().split("-")[1]);}
    static String name(File file){
        String id=file.getName().split("-")[2].split("[.]")[0];
        java.text.SimpleDateFormat stamp=new java.text.SimpleDateFormat("yyyy-MM-dd_HH-mm-ss_SSS",Locale.ROOT);
        stamp.setTimeZone(TimeZone.getTimeZone("UTC"));
        return "Spurfalke_"+stamp.format(new Date(time(file)))+"Z_"+(front(file)?"Front":"Rueck")+
                "_"+id.substring(Math.max(0,id.length()-8))+".mp4";
    }
    private static File marker(File file){
        return new File(file.getParentFile(),file.getName().replaceFirst("(?:-saved)?[.](?:part|mp4)$",".upload"));
    }
    static boolean pending(File f){return marker(f).isFile();}
    static boolean remove(File f){
        if(!f.delete())return false;
        marker(f).delete();return true;
    }
    void uploaded(File f)throws IOException{
        if(!f.isFile())return;
        File flag=marker(f);
        if(!flag.delete() && flag.exists())throw new IOException();
        prune(front(f));
    }
    List<File> list(){
        File[] result=root.listFiles((dir,name)->name.matches("(front|back)-[0-9]{1,16}-[0-9]+(-saved)?[.]mp4"));
        if(result==null)return Collections.emptyList();
        Arrays.sort(result,(a,b)->Long.compare(time(b),time(a)));
        return Arrays.asList(result);
    }
    File begin(boolean front)throws IOException{
        return File.createTempFile((front?"front-":"back-")+System.currentTimeMillis()+"-",".part",root);
    }
    private File rename(File file,boolean locked)throws IOException{
        String name=file.getName().replaceFirst("(?:-saved)?[.](?:part|mp4)$","")+(locked?"-saved.mp4":".mp4");
        File out=new File(root,name);
        if(!file.equals(out) && (out.exists() || !file.renameTo(out)))throw new IOException("Clip nicht gespeichert");
        return out;
    }
    synchronized File finish(File file,boolean protect)throws IOException{
        return finish(file,protect,app!=null && DashBackup.enabled(app));
    }
    File finish(File file,boolean protect,boolean upload)throws IOException{
        if(upload && !marker(file).createNewFile())throw new IOException("Warteschlange");
        File out=rename(file,protect);
        if(upload && app!=null)DashBackup.schedule(app,false);
        prune(front(out));
        return out;
    }
    private void prune(boolean front)throws IOException{
        int count=0;
        for(File other:list())if(!saved(other) && front(other)==front && ++count>LIMIT && !pending(other)
                && !other.delete() && other.exists())throw new IOException("Alten Clip nicht entfernt");
    }
    synchronized File protect(File file)throws IOException{return rename(file,true);}
}
