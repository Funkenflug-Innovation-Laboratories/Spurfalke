package at.mlautner.morlidrive;

import android.content.Context;
import android.media.*;
import android.os.*;
import android.speech.tts.*;
import android.widget.Toast;
import java.io.IOException;
import java.util.*;

/** One short line at a time. Navigation always has priority over lines and previews. */
final class VoicePlayer {
    private static VoicePlayer current;
    private final Context app;
    private final Handler main=new Handler(Looper.getMainLooper());
    private final boolean preview;
    private final VoiceLine line;
    private final AudioManager audio;
    private AudioFocusRequest focus;
    private TextToSpeech speech;
    private MediaPlayer media;
    private boolean retry;

    private VoicePlayer(Context c,VoiceLine source,boolean preview){
        app=c.getApplicationContext();
        line=new VoiceLine(source.json());
        audio=app.getSystemService(AudioManager.class);
        this.preview=preview;
    }
    static boolean active(){return current!=null;}
    static void stop(){if(current!=null)current.close();}
    static void stopAutomatic(){if(current!=null && !current.preview)current.close();}
    static void stopPreview(){if(current!=null && current.preview)current.close();}
    static boolean play(Context c,VoiceLine line,boolean preview){
        if(NavTools.busy()){
            if(preview)Toast.makeText(c,"Die Navigation spricht gerade.",Toast.LENGTH_SHORT).show();
            return false;
        }
        stop();
        VoicePlayer player=new VoicePlayer(c,line,preview);
        current=player;player.start();
        return current==player;
    }
    static String engine(Context c,VoiceLine line){
        return line.engine.isEmpty()?NavTools.prefs(c).getString("ttsEngine",""):line.engine;
    }
    static boolean local(Voice v){
        return v!=null && !v.isNetworkConnectionRequired() &&
                !v.getFeatures().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED);
    }
    static List<Voice> voices(TextToSpeech tts){
        Set<Voice> available=tts.getVoices();
        List<Voice> voices=new ArrayList<>();
        if(available!=null)for(Voice v:available)if(local(v))voices.add(v);
        voices.sort(Comparator.comparing((Voice v)->!"de".equals(v.getLocale().getLanguage()))
                .thenComparing(v->v.getLocale().toLanguageTag()).thenComparing(Voice::getName));
        return voices;
    }
    private void start(){
        main.postDelayed(()->{if(current==this)error();},10000);
        try{
            if(line.clip()){
                media=new MediaPlayer();
                media.setAudioAttributes(NavTools.attributes());
                media.setVolume(line.volume/100f,line.volume/100f);
                media.setOnCompletionListener(mp->close());
                media.setOnErrorListener((mp,what,extra)->{error();return true;});
                media.setOnPreparedListener(mp->{
                    if(current!=this)return;
                    try{
                        if(!focus()){close();return;}
                        mp.setPlaybackParams(new PlaybackParams().allowDefaults().setSpeed(line.rate/100f).setPitch(line.pitch/100f));
                        mp.start();
                    }catch(RuntimeException invalid){error();}
                });
                media.setDataSource(line.file(app).getAbsolutePath());
                media.prepareAsync();
            }else{
                String engine=retry?"":engine(app,line);
                TextToSpeech.OnInitListener listener=status->main.post(()->{
                    if(current!=this)return;
                    try{if(status!=TextToSpeech.SUCCESS || !speak())error();}
                    catch(RuntimeException denied){error();}
                });
                speech=engine.isEmpty()?new TextToSpeech(app,listener):new TextToSpeech(app,listener,engine);
            }
        }catch(IOException | RuntimeException invalid){error();}
    }
    private boolean speak(){
        if(!retry && !line.voice.isEmpty()){
            Voice selected=null;
            for(Voice option:voices(speech))if(option.getName().equals(line.voice)){selected=option;break;}
            if(selected==null || speech.setVoice(selected)!=TextToSpeech.SUCCESS)return false;
        }else if(!NavTools.german(speech))return false;
        speech.setAudioAttributes(NavTools.attributes());
        speech.setOnUtteranceProgressListener(new UtteranceProgressListener(){
            public void onStart(String id){}
            public void onDone(String id){main.post(VoicePlayer.this::close);}
            public void onError(String id){main.post(VoicePlayer.this::error);}
        });
        if(speech.setSpeechRate(line.rate/100f)!=TextToSpeech.SUCCESS ||
                speech.setPitch(line.pitch/100f)!=TextToSpeech.SUCCESS)return false;
        Bundle options=new Bundle();
        options.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME,line.volume/100f);
        if(!focus()){close();return true;}
        return speech.speak(line.text,TextToSpeech.QUEUE_FLUSH,options,line.id)==TextToSpeech.SUCCESS;
    }
    private boolean focus(){
        if(NavTools.busy())return false;
        main.removeCallbacksAndMessages(null);
        main.postDelayed(this::close,130000);
        if(audio==null)return true;
        focus=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(NavTools.attributes()).setOnAudioFocusChangeListener(change->{
                    if(change<0)close();
                },main).build();
        return audio.requestAudioFocus(focus)==AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
    }
    private void error(){
        if(current!=this)return;
        close();
        if(!preview && !retry && !line.clip()){
            VoicePlayer replacement=new VoicePlayer(app,line,false);
            replacement.retry=true;
            current=replacement;
            replacement.start();
        }else if(preview)Toast.makeText(app,line.clip()?"Audio nicht abspielbar. Datei prüfen.":"Offline-Stimme nicht verfügbar. Andere Stimme oder Engine wählen.",Toast.LENGTH_LONG).show();
    }
    private void close(){
        if(current!=this)return;
        current=null;
        main.removeCallbacksAndMessages(null);
        if(speech!=null){speech.stop();speech.shutdown();}
        if(media!=null)media.release();
        if(focus!=null && audio!=null)audio.abandonAudioFocusRequest(focus);
    }
}
