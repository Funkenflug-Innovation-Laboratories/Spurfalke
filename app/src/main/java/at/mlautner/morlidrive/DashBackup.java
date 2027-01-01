package at.mlautner.morlidrive;

import android.app.job.*;
import android.content.*;
import java.io.*;
import java.security.*;
import java.util.*;
import jcifs.CIFSContext;
import jcifs.smb.*;
import org.json.JSONArray;

/** Each closed video has a durable queue marker until the NAS copy has been read back. */
public final class DashBackup extends JobService {
    static final int ID=1022;
    private volatile JobParameters current;
    private static volatile boolean running;
    static SharedPreferences prefs(Context c){return c.getSharedPreferences("dashcam",MODE_PRIVATE);}
    static boolean enabled(Context c){return prefs(c).getBoolean("upload",false);}
    static void enable(Context c,boolean on){
        prefs(c).edit().putBoolean("upload",on).remove("status").apply();
        if(on)schedule(c,true);
        else c.getSystemService(JobScheduler.class).cancel(ID);
    }
    static void schedule(Context c,boolean force){
        if(!enabled(c) || running || !NasJob.prefs(c).getBoolean("on",false))return;
        try{
            JobScheduler scheduler=c.getSystemService(JobScheduler.class);
            if(!force && scheduler.getPendingJob(ID)!=null)return;
            JobInfo info=new JobInfo.Builder(ID,new ComponentName(c,DashBackup.class))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true)
                    .setMinimumLatency(3000).setBackoffCriteria(60000,JobInfo.BACKOFF_POLICY_LINEAR).build();
            if(scheduler.schedule(info)!=JobScheduler.RESULT_SUCCESS)throw new IllegalStateException();
        }catch(RuntimeException denied){prefs(c).edit().putString("status","Planung fehlgeschlagen · erneut versuchen").apply();}
    }
    private boolean ready(JobParameters job,String wifi,String path){
        SharedPreferences nas=NasJob.prefs(this);
        return job==current && enabled(this) && nas.getBoolean("on",false) &&
                path.equals(nas.getString("dest","")) && wifi.equals(nas.getString("wifi","")) &&
                !wifi.isEmpty() && wifi.equals(NasJob.wifi(this));
    }
    interface Guard {void check()throws IOException;}
    static byte[] stream(InputStream from,OutputStream to,Guard guard)throws IOException{
        MessageDigest hash;
        try{hash=MessageDigest.getInstance("SHA-256");}catch(NoSuchAlgorithmException e){throw new IOException(e);}
        byte[] block=new byte[65536];int count=0;
        for(int n;(n=from.read(block))!=-1;){
            if(count++%8==0)guard.check();
            hash.update(block,0,n);
            if(to!=null)to.write(block,0,n);
        }
        guard.check();
        if(count==0)throw new IOException();
        return hash.digest();
    }
    static void verify(byte[] hash,InputStream input,Guard guard)throws IOException{
        if(!MessageDigest.isEqual(hash,stream(input,null,guard)))throw new IOException("Prüfsumme");
    }
    private static void upload(File file,String dir,CIFSContext ctx,Guard guard)throws IOException{
        guard.check();
        String dest=dir+DashClips.name(file);
        try(SmbFile tmp=new SmbFile(dest+".part",ctx);SmbFile remote=new SmbFile(dest,ctx)){
            byte[] hash;
            boolean found=remote.exists();
            try(InputStream local=new FileInputStream(file);OutputStream out=found?null:tmp.openOutputStream()){
                hash=stream(local,out,guard);
            }
            try(InputStream input=(found?remote:tmp).openInputStream()){verify(hash,input,guard);}
            guard.check();
            if(!found)tmp.renameTo(remote);
        }
    }
    static List<File> queue(DashClips files){
        ArrayList<File> pending=new ArrayList<>();
        for(File f:files.list())if(DashClips.pending(f))pending.add(f);
        Collections.reverse(pending);
        return pending;
    }
    private void runQueue(JobParameters job)throws Exception{
        DashClips files=new DashClips(getNoBackupFilesDir());
        List<File> todo=queue(files);
        if(todo.isEmpty())return;
        SharedPreferences nas=NasJob.prefs(this);
        String wifi=nas.getString("wifi",""),path=nas.getString("dest","");
        Guard guard=()->{if(!ready(job,wifi,path))throw new InterruptedIOException();};
        if(!NasJob.valid(path))throw new IOException();
        guard.check();
        JSONArray auth=new JSONArray(new ApiCredentials(this,"nasLogin").load(path+"|"+wifi));
        CIFSContext ctx=NasJob.client(auth.getString(0),auth.getString(1));
        String dir="smb://"+path+"/Dashcam/";
        try(SmbFile folder=new SmbFile(dir,ctx)){
            guard.check();
            if(!folder.exists())folder.mkdir();
            for(File f:todo){
                if(!f.isFile() || !DashClips.pending(f))continue;
                prefs(this).edit().putString("status","Übertrage und prüfe …").apply();
                upload(f,dir,ctx,guard);
                files.uploaded(f);DashcamService.libraryChange++;
            }
        }finally{ctx.close();}
    }
    @Override public synchronized boolean onStartJob(JobParameters job){
        if(!enabled(this) || !NasJob.prefs(this).getBoolean("on",false))return false;
        current=job;running=true;
        new Thread(()->{
            boolean retry=true;
            String message="NAS nicht erreichbar · neuer Versuch folgt";
            try{
                runQueue(job);
                retry=false;message="NAS · Übertragung abgeschlossen";
            }catch(InterruptedIOException interrupted){message="Wartet auf Heim-WLAN ohne VPN";}
            catch(SmbAuthException auth){message="NAS-Zugang prüfen";retry=false;}
            catch(Exception | LinkageError failure){/* Keep every pending clip for a later attempt. */}
            synchronized(this){
                if(current!=job)return;
                current=null;running=false;
                prefs(this).edit().putString("status",message).apply();
                jobFinished(job,retry);
                if(!retry && message.startsWith("NAS ·") && !queue(new DashClips(getNoBackupFilesDir())).isEmpty())schedule(this,true);
            }
        },"Dashcam-NAS").start();
        return true;
    }
    @Override public synchronized boolean onStopJob(JobParameters job){
        if(current==job){current=null;running=false;}
        return enabled(this) && NasJob.prefs(this).getBoolean("on",false);
    }
}
