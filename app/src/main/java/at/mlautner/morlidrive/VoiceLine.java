package at.mlautner.morlidrive;

import android.content.Context;
import android.content.SharedPreferences;
import android.media.MediaMetadataRetriever;
import android.net.Uri;
import java.io.*;
import java.util.*;
import org.json.*;

/** Device-local library. The rotation cursors are local to each event. */
final class VoiceLine {
    static final int MAX_BYTES=12*1024*1024;
    String id=UUID.randomUUID().toString(),text="",engine="",voice="",audio="",name="";
    final EnumSet<VoiceEvent> events=EnumSet.of(VoiceEvent.LONG,VoiceEvent.TRAFFIC);
    boolean automatic=true;
    String triggers(){
        if(!automatic)return "Pausiert";
        if(events.isEmpty())return "Nur manuell";
        List<String> names=new ArrayList<>();
        for(VoiceEvent e:events)names.add(e.label);
        return String.join(" · ",names);
    }
    int volume=100,rate=100,pitch=100;
    boolean clip(){return !audio.isEmpty();}
    String label(){return clip()?name:text;}
    static File folder(Context c){return new File(c.getNoBackupFilesDir(),"voice-lines");}
    File file(Context c){return new File(folder(c),audio);}
    private static int clamp(int value,int min,int max){return Math.max(min,Math.min(value,max));}
    VoiceLine(){}
    VoiceLine(JSONObject j){
        id=j.optString("id",id);text=j.optString("text","");
        engine=j.optString("engine","");voice=j.optString("voice","");
        name=j.optString("name","");
        automatic=j.optBoolean("automatic",true);
        String path=j.optString("audio","");
        if(path.matches("[a-f0-9-]{36}[.]clip"))audio=path;
        for(VoiceEvent e:VoiceEvent.values()){
            if(j.optBoolean(e.key,events.contains(e)))events.add(e);
            else events.remove(e);
        }
        rate=clamp(j.optInt("rate",100),50,200);
        pitch=clamp(j.optInt("pitch",100),50,200);
        volume=clamp(j.optInt("volume",100),0,100);
    }
    JSONObject json(){
        try{
            JSONObject row=new JSONObject().put("id",id).put("text",text).put("engine",engine).put("voice",voice)
                    .put("audio",audio).put("name",name).put("volume",volume).put("rate",rate).put("pitch",pitch)
                    .put("automatic",automatic);
            for(VoiceEvent e:VoiceEvent.values())row.put(e.key,events.contains(e));
            return row;
        }catch(JSONException invalid){throw new IllegalStateException(invalid);}
    }
    static List<VoiceLine> read(Context c){
        List<VoiceLine> lines=new ArrayList<>();
        String stored=NavTools.prefs(c).getString("voiceLines",null);
        if(stored!=null)try{
            JSONArray array=new JSONArray(stored);
            for(int i=0;i<array.length();i++){
                JSONObject entry=array.optJSONObject(i);
                if(entry!=null)lines.add(new VoiceLine(entry));
            }
            return lines;
        }catch(JSONException invalid){lines.clear();}
        VoiceLine original=new VoiceLine();original.id="standard";original.text=BreakReminder.PHRASE;
        lines.add(original);
        return lines;
    }
    static synchronized void save(Context c,VoiceLine line,boolean delete){
        List<VoiceLine> lines=read(c);
        VoiceLine previous=null;
        int index=0;
        for(VoiceLine l:lines){
            if(l.id.equals(line.id)){previous=l;break;}
            index++;
        }
        if(previous!=null)lines.remove(index);
        if(!delete)lines.add(index,line);
        JSONArray array=new JSONArray();
        for(VoiceLine l:lines)array.put(l.json());
        NavTools.prefs(c).edit().putString("voiceLines",array.toString()).apply();
        if(previous!=null && previous.clip() && (delete || !previous.audio.equals(line.audio)))
            discard(c,previous.audio);
    }
    static void discard(Context c,String path){
        if(!path.matches("[a-f0-9-]{36}[.]clip"))return;
        for(VoiceLine item:read(c))if(item.audio.equals(path))return;
        new File(folder(c),path).delete();
    }
    static VoiceLine next(Context c,VoiceEvent event){
        SharedPreferences prefs=NavTools.prefs(c);
        String last=prefs.getString(event.cursor,"");
        List<VoiceLine> lines=read(c);
        lines.removeIf(item->!item.automatic || !item.events.contains(event) || item.volume==0 ||
                (item.clip()?!item.file(c).isFile():item.text.trim().isEmpty()));
        if(lines.isEmpty())return null;
        if(event==VoiceEvent.RIDE){
            Set<String> used=prefs.getStringSet("ridePlayed",Collections.emptySet());
            List<VoiceLine> remaining=new ArrayList<>();
            for(VoiceLine item:lines)if(!used.contains(item.id))remaining.add(item);
            if(remaining.isEmpty())remaining=lines;
            String previous=prefs.getString("lastAutomatic","");
            if(remaining.size()>1)remaining.removeIf(item->item.id.equals(previous));
            Collections.shuffle(remaining);
            return remaining.get(0);
        }
        int start=0;
        for(int i=0;i<lines.size();i++)if(lines.get(i).id.equals(last))start=i+1;
        return lines.get(start%lines.size());
    }
    static void advance(Context c,VoiceLine line,VoiceEvent event){
        SharedPreferences p=NavTools.prefs(c);
        SharedPreferences.Editor edit=p.edit().putString(event.cursor,line.id).putString("lastAutomatic",line.id);
        if(event==VoiceEvent.RIDE){
            Set<String> played=new HashSet<>(p.getStringSet("ridePlayed",Collections.emptySet()));
            if(played.contains(line.id))played.clear();
            played.add(line.id);
            edit.putStringSet("ridePlayed",played);
        }
        edit.apply();
    }
    static String copyAudio(Context c,Uri uri)throws IOException{
        if(!"content".equals(uri.getScheme()))throw new IOException();
        try(InputStream input=c.getContentResolver().openInputStream(uri)){
            return copyAudio(c,input);
        }
    }
    static String copyAudio(Context c,InputStream input)throws IOException{
        File dir=folder(c);
        if(!dir.isDirectory() && !dir.mkdirs())throw new IOException();
        File target=new File(dir,UUID.randomUUID()+".clip");
        boolean valid=false;
        try{
            try(OutputStream out=new FileOutputStream(target)){
                if(input==null)throw new IOException();
                byte[] buffer=new byte[32768];
                int total=0;
                for(int n;(n=input.read(buffer))!=-1;){
                    if((total+=n)>MAX_BYTES)throw new IOException();
                    out.write(buffer,0,n);
                }
            }
            MediaMetadataRetriever probe=new MediaMetadataRetriever();
            try{
                probe.setDataSource(target.getAbsolutePath());
                if(!"yes".equals(probe.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO))
                        || "yes".equals(probe.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO)))throw new IOException();
                long ms=Long.parseLong(probe.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION));
                if(ms<1 || ms>60000)throw new IOException();
            }finally{probe.release();}
            valid=true;
            return target.getName();
        }finally{if(!valid)target.delete();}
    }
}
