package at.mlautner.morlidrive;

import android.content.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.zip.*;
import org.json.*;

/** Only the voice library and its own switches travel between devices. */
final class VoicePack {
    private static final String MANIFEST="spurfalke.json";
    private static final int LIMIT=256*1024*1024, META=1024*1024, COUNT=500;

    private static void check(boolean ok)throws IOException{
        if(!ok)throw new IOException("Ungültiges Sprachpaket");
    }
    private static int copy(InputStream in,OutputStream out,int max)throws IOException{
        check(in!=null && out!=null);
        byte[] buf=new byte[32768];int total=0;
        for(int n;(n=in.read(buf))!=-1;){
            check((total+=n)<=max);
            out.write(buf,0,n);
        }
        check(total>0);
        return total;
    }
    private static JSONObject settings(SharedPreferences p)throws JSONException{
        JSONObject obj=new JSONObject();
        obj.put(VoiceEvent.MASTER,p.getBoolean(VoiceEvent.MASTER,true));
        for(VoiceEvent e:VoiceEvent.values())if(e!=VoiceEvent.RIDE)obj.put(e.setting(),p.getBoolean(e.setting(),true));
        obj.put(RideTimer.KEY,p.getString(RideTimer.KEY,"OFF"));
        obj.put(RideTimer.MIN,p.getInt(RideTimer.MIN,10));
        obj.put(RideTimer.MAX,p.getInt(RideTimer.MAX,15));
        return obj;
    }
    static int write(Context c,OutputStream target)throws Exception{
        List<VoiceLine> lines=VoiceLine.read(c);
        check(target!=null && !lines.isEmpty() && lines.size()<=COUNT);
        JSONArray array=new JSONArray();
        long bytes=0;
        for(VoiceLine item:lines){
            if(item.clip()){
                long length=item.file(c).length();
                check(length>0 && length<=VoiceLine.MAX_BYTES);
                bytes+=length;
            }
            array.put(item.json());
        }
        SharedPreferences p=NavTools.prefs(c);
        byte[] meta=new JSONObject().put("format","Spurfalke.VoiceLines").put("version",1)
                .put("settings",settings(p)).put("engine",p.getString("ttsEngine",""))
                .put("lines",array).toString().getBytes(StandardCharsets.UTF_8);
        check(meta.length<=META && bytes<=LIMIT-2*META);
        try(ZipOutputStream zip=new ZipOutputStream(new BufferedOutputStream(target))){
            zip.putNextEntry(new ZipEntry(MANIFEST));zip.write(meta);zip.closeEntry();
            for(int i=0;i<lines.size();i++){
                VoiceLine item=lines.get(i);
                if(!item.clip())continue;
                zip.putNextEntry(new ZipEntry("audio/"+i+".clip"));
                try(InputStream input=new FileInputStream(item.file(c))){copy(input,zip,VoiceLine.MAX_BYTES);}
                zip.closeEntry();
            }
        }
        return lines.size();
    }
    private static ZipEntry entry(ZipFile zip,String name,int limit)throws IOException{
        ZipEntry e=zip.getEntry(name);
        check(e!=null && !e.isDirectory() && e.getSize()>0 && e.getSize()<=limit);
        return e;
    }
    static int read(Context c,InputStream input,boolean replace)throws Exception{
        File tmp=File.createTempFile("voice-",".zip",c.getCacheDir());
        List<File> staged=new ArrayList<>();
        boolean success=false;
        try{
            try(FileOutputStream out=new FileOutputStream(tmp)){copy(input,out,LIMIT);}
            SharedPreferences p=NavTools.prefs(c);
            String original=p.getString("voiceLines",null);
            Map<String,VoiceLine> merged=new LinkedHashMap<>();
            List<VoiceLine> old=VoiceLine.read(c);
            if(!replace)for(VoiceLine item:old)merged.put(item.id,item);
            Set<String> seen=new HashSet<>();
            SharedPreferences.Editor edit=p.edit();
            try(ZipFile zip=new ZipFile(tmp)){
                check(zip.size()<=COUNT+1);
                ZipEntry head=entry(zip,MANIFEST,META);
                ByteArrayOutputStream text=new ByteArrayOutputStream();
                try(CheckedInputStream in=new CheckedInputStream(zip.getInputStream(head),new CRC32())){
                    copy(in,text,META);check(in.getChecksum().getValue()==head.getCrc());
                }
                JSONObject obj=new JSONObject(text.toString("UTF-8"));
                check("Spurfalke.VoiceLines".equals(obj.getString("format")) && obj.getInt("version")==1);
                JSONObject opts=obj.getJSONObject("settings");
                RideTimer.Frequency mode=RideTimer.Frequency.valueOf(opts.getString(RideTimer.KEY));
                int min=opts.getInt(RideTimer.MIN),max=opts.getInt(RideTimer.MAX);
                check(RideTimer.valid(min,max));
                edit.putString(RideTimer.KEY,mode.name()).putInt(RideTimer.MIN,min).putInt(RideTimer.MAX,max);
                edit.putBoolean(VoiceEvent.MASTER,opts.getBoolean(VoiceEvent.MASTER));
                for(VoiceEvent event:VoiceEvent.values()){
                    if(event!=VoiceEvent.RIDE)edit.putBoolean(event.setting(),opts.getBoolean(event.setting()));
                    edit.remove(event.cursor);
                }
                edit.remove("ridePlayed").remove("lastAutomatic");
                String engine=obj.optString("engine","");
                check(engine.length()<=255);
                JSONArray array=obj.getJSONArray("lines");
                check(array.length()>0 && array.length()<=COUNT);
                long total=0;
                for(int i=0;i<array.length();i++){
                    JSONObject row=array.getJSONObject(i);
                    VoiceLine item=new VoiceLine(row);
                    check(row.has("id") && item.id.matches("[A-Za-z0-9_-]{1,80}") && seen.add(item.id));
                    check(!item.label().trim().isEmpty() && item.label().length()<=512 &&
                            item.engine.length()<=255 && item.voice.length()<=512 && item.audio.equals(row.getString("audio")));
                    if(item.clip()){
                        ZipEntry e=entry(zip,"audio/"+i+".clip",VoiceLine.MAX_BYTES);
                        check((total+=e.getSize())<=LIMIT-2*META);
                        try(CheckedInputStream in=new CheckedInputStream(zip.getInputStream(e),new CRC32())){
                            item.audio=VoiceLine.copyAudio(c,in);
                            staged.add(item.file(c));
                            check(in.getChecksum().getValue()==e.getCrc() && item.file(c).length()==e.getSize());
                        }
                    }else if(item.engine.isEmpty() && !engine.equals(p.getString("ttsEngine","")))item.engine=engine;
                    merged.put(item.id,item);
                }
                check(staged.size()+1==zip.size());
            }
            JSONArray saved=new JSONArray();
            for(VoiceLine item:merged.values())saved.put(item.json());
            synchronized(VoiceLine.class){
                check(Objects.equals(original,p.getString("voiceLines",null)));
                SharedPreferences.Editor rollback=p.edit().putString("voiceLines",original);
                JSONObject before=settings(p);
                rollback.putBoolean(VoiceEvent.MASTER,before.getBoolean(VoiceEvent.MASTER));
                for(VoiceEvent e:VoiceEvent.values())if(e!=VoiceEvent.RIDE)rollback.putBoolean(e.setting(),before.getBoolean(e.setting()));
                rollback.putString(RideTimer.KEY,before.getString(RideTimer.KEY)).putInt(RideTimer.MIN,before.getInt(RideTimer.MIN))
                        .putInt(RideTimer.MAX,before.getInt(RideTimer.MAX));
                if(!edit.putString("voiceLines",saved.toString()).commit()){
                    rollback.commit();throw new IOException("Speichern fehlgeschlagen");
                }
                success=true;
                Set<String> keep=new HashSet<>();
                for(VoiceLine item:merged.values())keep.add(item.audio);
                for(VoiceLine item:old)if(item.clip() && !keep.contains(item.audio))item.file(c).delete();
            }
            return seen.size();
        }finally{
            tmp.delete();
            if(!success)for(File file:staged)file.delete();
        }
    }
}
