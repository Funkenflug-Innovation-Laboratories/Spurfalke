package at.mlautner.morlidrive;

import android.app.*;
import android.content.*;
import android.content.pm.ResolveInfo;
import android.database.Cursor;
import android.net.Uri;
import android.os.*;
import android.provider.OpenableColumns;
import android.speech.tts.*;
import android.text.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.json.*;
import static at.mlautner.morlidrive.DriveUi.*;

public final class VoiceLinesActivity extends Activity {
    private static final int PICK=14,EXPORT_PACK=15,IMPORT_PACK=16;
    private static final java.util.concurrent.atomic.AtomicBoolean transferring=new java.util.concurrent.atomic.AtomicBoolean();
    private DriveUi ui;
    private VoiceLine draft;
    private EditText content;
    private TextToSpeech probe;
    private int generation;
    private final Map<String,String> engines=new LinkedHashMap<>();
    private boolean importing;

    static void open(Context c){
        if(!NavTools.locked(c))c.startActivity(new Intent(c,VoiceLinesActivity.class));
    }
    @Override public void onCreate(Bundle state){
        super.onCreate(state);ui=new DriveUi(this);
        for(ResolveInfo info:getPackageManager().queryIntentServices(new Intent(TextToSpeech.Engine.INTENT_ACTION_TTS_SERVICE),0)){
            if(!info.serviceInfo.exported || !info.serviceInfo.enabled)continue;
            String pkg=info.serviceInfo.packageName;
            engines.put(pkg,pkg.equals("com.samsung.SMT")?"Samsung":pkg.equals("com.google.android.tts")?"Google":
                    pkg.equals("com.k2fsa.sherpa.onnx.tts.engine")?"sherpa-onnx":
                    info.loadLabel(getPackageManager()).toString());
        }
        if(state!=null && state.containsKey("draft"))try{draft=new VoiceLine(new JSONObject(state.getString("draft")));}
        catch(JSONException ignored){}
        if(draft==null)library();else edit();
    }
    private void note(String text){Toast.makeText(this,text,Toast.LENGTH_LONG).show();}
    private LinearLayout page(String title){
        LinearLayout body=ui.column(),head=ui.row();
        head.addView(ui.title(title,26,TEXT),new LinearLayout.LayoutParams(0,-2,1));
        head.addView(ui.link("Zurück",this::back),-2,-2);
        body.addView(head,-1,ui.dp(60));
        ScrollView scroll=ui.scroll(body);
        scroll.setBackground(ui.look.backdrop());
        scroll.setOnApplyWindowInsetsListener((v,insets)->{
            v.setPadding(ui.dp(16)+insets.getSystemWindowInsetLeft(),ui.dp(8)+insets.getSystemWindowInsetTop(),
                    ui.dp(16)+insets.getSystemWindowInsetRight(),ui.dp(22)+insets.getSystemWindowInsetBottom());
            return insets;
        });
        body.setFocusableInTouchMode(true);
        setContentView(scroll);
        return body;
    }
    private String engineName(String key,boolean global){
        if(key.isEmpty())return global?"Android-Standard":"Wie Navigation";
        return engines.getOrDefault(key,"Nicht installiert");
    }
    private void library(){
        stopProbe();VoicePlayer.stopPreview();draft=null;content=null;
        LinearLayout body=page("Voice Lines");
        LinearLayout nav=ui.card(body,"Sprachausgabe",TEXT);
        String current=NavTools.prefs(this).getString("ttsEngine","");
        ui.action(nav,"Navigation · "+engineName(current,true),ACCENT,()->chooseEngine(true));
        SharedPreferences p=NavTools.prefs(this);
        Switch master=new Switch(this);
        master.setText(R.string.voice_automatic);master.setTextColor(TEXT);master.setMinHeight(ui.dp(48));
        master.setChecked(p.getBoolean(VoiceEvent.MASTER,true));
        master.setOnCheckedChangeListener((v,on)->{
            p.edit().putBoolean(VoiceEvent.MASTER,on).apply();
            if(!on){DriveVoices.clear();VoicePlayer.stopAutomatic();}
        });
        ui.add(nav,master);
        ui.add(nav,ui.text("Dieser Schalter gilt auch für Pausenansagen. Navi und Hörproben bleiben unverändert.",14,MUTED));
        if(!p.getBoolean("voice",true))
            ui.add(nav,ui.text("Sprachansagen sind unter „Navigation und Sprachansagen“ aus.",14,AMBER));
        RideTimer.Frequency mode=RideTimer.Frequency.of(p.getString(RideTimer.KEY,"OFF"));
        String interval=mode.label;
        if(mode==RideTimer.Frequency.CUSTOM){
            int min=p.getInt(RideTimer.MIN,10),max=p.getInt(RideTimer.MAX,15);
            if(!RideTimer.valid(min,max)){min=10;max=15;}
            interval=(min==max?String.valueOf(min):min+"–"+max)+" Min.";
        }
        ui.action(nav,"Unterwegs · "+interval,ACCENT,this::chooseFrequency);
        ui.action(nav,"Anlässe auswählen",ACCENT,this::chooseEvents);
        ui.add(nav,ui.text("Unterwegs mischt Spurfalke die ausgewählten Sprüche. Nur Fahrzeit zählt. Das Navi hat Vorrang.",14,MUTED));
        ui.add(body,ui.title("Meine Ansagen",20,TEXT));
        ui.add(body,ui.text("Tippe auf einen Spruch, um seine Anlässe zu wählen. Bei festen Anlässen wechseln die Sprüche der Reihe nach.",14,MUTED));
        ui.add(body,ui.button("+  Neue Voice Line",ACCENT,true,()->{draft=new VoiceLine();edit();}));
        ui.action(body,"Audiodatei importieren",ACCENT,this::pick);
        ui.action(body,"Sprachpaket übertragen",ACCENT,this::packageMenu);
        for(VoiceLine line:VoiceLine.read(this)){
            LinearLayout row=ui.column();row.setPadding(ui.dp(13),ui.dp(9),ui.dp(13),ui.dp(10));
            row.setBackground(ui.pressable(SURFACE,18));
            LinearLayout title=ui.row();
            TextView label=ui.title(line.label(),17,TEXT);label.setMaxLines(2);label.setEllipsize(TextUtils.TruncateAt.END);
            title.addView(label,new LinearLayout.LayoutParams(0,-2,1));
            Button listen=ui.button("▶",ACCENT,false,()->preview(line));
            listen.setContentDescription("Anhören · "+line.label());
            title.addView(listen,ui.dp(48),ui.dp(48));
            row.addView(title,-1,-2);
            String triggers=line.triggers();
            ui.add(row,ui.text(triggers+"  ·  "+(line.clip()?"Audiodatei":engineName(line.engine,false))+"  ·  "+line.volume+" %",13,MUTED));
            row.setOnClickListener(v->{draft=line;edit();});
            ui.add(body,row);
        }
        ui.action(body,"Wiedergabe stoppen",MUTED,VoicePlayer::stopPreview);
    }
    private void chooseEvents(){
        SharedPreferences p=NavTools.prefs(this);
        LinearLayout box=ui.column();
        ui.add(box,ui.text("Schalte Anlässe für alle Sprüche ein oder aus. Die Zuordnungen bleiben gespeichert.",15,MUTED));
        for(VoiceEvent event:VoiceEvent.values()){
            if(event==VoiceEvent.RIDE)continue;
            CheckBox option=new CheckBox(this);
            option.setText(event.label);option.setTextColor(TEXT);option.setMinHeight(ui.dp(48));
            option.setChecked(p.getBoolean(event.setting(),true));
            option.setOnCheckedChangeListener((v,on)->p.edit().putBoolean(event.setting(),on).apply());
            box.addView(option,-1,-2);
        }
        new DriveDialog(this).setTitle("Anlässe auswählen").setView(ui.scroll(box))
                .setPositiveButton("Fertig",null).show();
    }
    private void chooseFrequency(){
        RideTimer.Frequency[] options=RideTimer.Frequency.values();
        String[] names=new String[options.length];
        for(int i=0;i<options.length;i++)names[i]=options[i].label;
        new DriveDialog(this).setTitle("Sprüche während der Fahrt").setItems(names,(d,i)->{
            if(options[i]==RideTimer.Frequency.CUSTOM){customFrequency();return;}
            NavTools.prefs(this).edit().putString(RideTimer.KEY,options[i].name()).apply();
            library();
        }).setNegativeButton("Abbrechen",null).show();
    }
    private void customFrequency(){
        SharedPreferences p=NavTools.prefs(this);
        LinearLayout box=ui.column();
        ui.add(box,ui.text("Wähle 1 bis "+RideTimer.LIMIT+" Minuten Fahrzeit. Für einen festen Abstand gib zweimal dieselbe Zahl ein.",15,MUTED));
        EditText from=ui.field(box,"Frühestens nach (Minuten)","10",String.valueOf(p.getInt(RideTimer.MIN,10)),InputType.TYPE_CLASS_NUMBER);
        EditText to=ui.field(box,"Spätestens nach (Minuten)","15",String.valueOf(p.getInt(RideTimer.MAX,15)),InputType.TYPE_CLASS_NUMBER);
        AlertDialog dialog=new DriveDialog(this).setTitle("Eigenes Intervall").setView(ui.scroll(box))
                .setNegativeButton("Abbrechen",null).setPositiveButton("Speichern",null).show();
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            int min=minutes(from),max=minutes(to);
            if(!RideTimer.valid(min,max)){
                EditText invalid=min<1 || min>RideTimer.LIMIT?from:to;
                invalid.setError(max>0 && max<min && invalid==to?"Wähle mindestens "+min+" Minuten."
                        :"Gib 1 bis "+RideTimer.LIMIT+" Minuten ein.");
                invalid.requestFocus();return;
            }
            p.edit().putString(RideTimer.KEY,RideTimer.Frequency.CUSTOM.name())
                    .putInt(RideTimer.MIN,min).putInt(RideTimer.MAX,max).apply();
            dialog.dismiss();library();
        });
    }
    private static int minutes(EditText input){
        try{return Integer.parseInt(input.getText().toString().trim());}
        catch(NumberFormatException invalid){return 0;}
    }
    private void chooseEngine(boolean global){
        capture();
        List<String> keys=new ArrayList<>(engines.keySet());keys.add(0,"");
        String[] names=new String[keys.size()];
        for(int i=0;i<names.length;i++)names[i]=engineName(keys.get(i),global);
        new DriveDialog(this).setTitle("Sprach-Engine").setItems(names,(d,i)->{
            if(global){
                NavTools.changeEngine(this,keys.get(i));library();
            }else{
                draft.engine=keys.get(i);draft.voice="";edit();
            }
        }).setNegativeButton("Abbrechen",null).show();
    }
    private void stopProbe(){
        generation++;
        if(probe!=null){probe.shutdown();probe=null;}
    }
    private void chooseVoice(Button button){
        capture();stopProbe();VoicePlayer.stopPreview();
        String engine=VoicePlayer.engine(this,draft);
        int request=generation;
        button.setEnabled(false);button.setText(R.string.voice_loading);
        Handler main=new Handler(Looper.getMainLooper());
        TextToSpeech.OnInitListener listener=status->main.post(()->{
            if(request!=generation || isFinishing() || isDestroyed())return;
            List<Voice> options=Collections.emptyList();
            try{if(status==TextToSpeech.SUCCESS)options=VoicePlayer.voices(probe);}
            catch(RuntimeException ignored){}
            stopProbe();button.setEnabled(true);button.setText(voiceName());
            List<String> names=new ArrayList<>(),labels=new ArrayList<>();
            names.add("");labels.add("Deutsch · automatisch");
            for(Voice v:options){
                names.add(v.getName());
                labels.add(v.getLocale().getDisplayName(Locale.GERMAN)+"\n"+v.getName());
            }
            if(options.isEmpty())note("Keine installierte Offline-Stimme gefunden.");
            new DriveDialog(this).setTitle("Offline-Stimme").setItems(labels.toArray(new String[0]),(d,i)->{
                draft.voice=names.get(i);button.setText(voiceName());
            }).setNegativeButton("Abbrechen",null).show();
        });
        try{probe=engine.isEmpty()?new TextToSpeech(this,listener):new TextToSpeech(this,listener,engine);}
        catch(RuntimeException unavailable){listener.onInit(TextToSpeech.ERROR);}
        main.postDelayed(()->{if(generation==request)listener.onInit(TextToSpeech.ERROR);},7000);
    }
    private String voiceName(){return draft.voice.isEmpty()?"Deutsch · automatisch":draft.voice;}
    private void edit(){
        stopProbe();VoicePlayer.stopPreview();
        LinearLayout body=page("Voice Line");
        LinearLayout source=ui.card(body,draft.clip()?"Audiodatei":"Sprachtext",TEXT);
        content=ui.field(source,draft.clip()?"Titel":"Was soll Spurfalke sagen?",draft.clip()?"Name":"Dein Spruch",
                draft.label(),InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_FLAG_MULTI_LINE);
        content.setSingleLine(false);content.setMaxLines(4);content.setFilters(new InputFilter[]{new InputFilter.LengthFilter(300)});
        content.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
        if(draft.clip()){
            ui.action(source,"Datei ersetzen",ACCENT,this::pick);
            ui.action(source,"Stattdessen Text sprechen",MUTED,()->{
                VoiceLine.discard(this,draft.audio);draft.audio="";edit();
            });
        }else{
            ui.action(source,"Engine · "+engineName(draft.engine,false),ACCENT,()->chooseEngine(false));
            Button voice=ui.button(voiceName(),ACCENT,false,()->{});
            voice.setOnClickListener(v->chooseVoice(voice));ui.add(source,voice);
            ui.add(source,ui.link("Eigene Audiodatei wählen",this::pick));
        }
        LinearLayout tuning=ui.card(body,"Klang",TEXT);
        slider(tuning,"Lautstärke",0,100,draft.volume,value->draft.volume=value);
        slider(tuning,"Tempo",50,200,draft.rate,value->draft.rate=value);
        slider(tuning,"Tonhöhe",50,200,draft.pitch,value->draft.pitch=value);
        LinearLayout listen=ui.row();
        listen.addView(ui.button("▶  Anhören",ACCENT,false,()->{capture();preview(draft);}),new LinearLayout.LayoutParams(0,-2,1));
        listen.addView(ui.link("Stopp",VoicePlayer::stopPreview),ui.dp(85),-2);
        ui.add(tuning,listen);
        LinearLayout when=ui.card(body,"Abspielen bei",TEXT);
        Switch automatic=new Switch(this);
        automatic.setText(R.string.voice_line_enabled);automatic.setTextColor(TEXT);
        automatic.setMinHeight(ui.dp(48));automatic.setChecked(draft.automatic);
        automatic.setOnCheckedChangeListener((v,on)->draft.automatic=on);
        ui.add(when,automatic);
        ui.add(when,ui.text("Mehrere Anlässe möglich. Ohne Auswahl spielt der Spruch nur auf Knopfdruck.",14,MUTED));
        for(VoiceEvent event:VoiceEvent.values()){
            CheckBox option=new CheckBox(this);
            option.setText(event.label);option.setTextColor(TEXT);option.setMinHeight(ui.dp(46));
            option.setChecked(draft.events.contains(event));
            option.setOnCheckedChangeListener((v,on)->{
                if(on)draft.events.add(event);else draft.events.remove(event);
            });
            when.addView(option,-1,-2);
        }
        ui.add(body,ui.button("Speichern",ACCENT,true,()->{
            capture();
            if(draft.label().isEmpty()){content.setError("Bitte ausfüllen");return;}
            if(importing){note("Import läuft noch");return;}
            VoiceLine.save(this,draft,false);library();
        }));
        boolean known=false;
        for(VoiceLine v:VoiceLine.read(this))if(v.id.equals(draft.id))known=true;
        if(known)ui.action(body,"Voice Line löschen",RED,()->new DriveDialog(this).setTitle("Voice Line löschen?")
                .setMessage("Auch die importierte Kopie wird entfernt. Die Originaldatei bleibt erhalten.")
                .setNegativeButton("Abbrechen",null).setPositiveButton("Löschen",(d,i)->{
                    VoiceLine.save(this,draft,true);VoiceLine.discard(this,draft.audio);library();
                }).show());
    }
    private void slider(LinearLayout box,String name,int min,int max,int value,java.util.function.IntConsumer change){
        TextView title=ui.title(name+"  ·  "+value+" %",15,TEXT);ui.add(box,title);
        SeekBar slider=new SeekBar(this);
        slider.setMin(min);slider.setMax(max);slider.setProgress(value);
        slider.setContentDescription(name);
        slider.setProgressTintList(android.content.res.ColorStateList.valueOf(ui.look.accent));
        slider.setThumbTintList(android.content.res.ColorStateList.valueOf(ui.look.accent));
        slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar s){}
            public void onStopTrackingTouch(SeekBar s){}
            public void onProgressChanged(SeekBar s,int progress,boolean user){
                change.accept(progress);updateText(title,name+"  ·  "+progress+" %");
            }
        });
        box.addView(slider,-1,ui.dp(42));
    }
    private void capture(){
        if(draft==null || content==null)return;
        String s=content.getText().toString().trim();
        if(draft.clip())draft.name=s;else draft.text=s;
    }
    private void preview(VoiceLine line){
        if(line.label().isEmpty()){note("Bitte Text oder Datei auswählen.");return;}
        if(line.volume==0){note("Lautstärke ist auf 0 % gestellt.");return;}
        VoicePlayer.play(this,line,true);
    }
    private void pick(){
        if(importing)return;
        capture();
        try{startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("audio/*")
                .addCategory(Intent.CATEGORY_OPENABLE),PICK);}
        catch(ActivityNotFoundException missing){note("Keine Dateiauswahl installiert.");}
    }
    private void packageMenu(){
        if(importing || transferring.get()){note("Übertragung läuft noch.");return;}
        new DriveDialog(this).setTitle("Sprachpaket übertragen")
                .setMessage("Das ZIP enthält deine Sprüche, Audiodateien, Klangregler, Anlässe und Intervalle. Installiere benötigte Sprachdienste separat. Speichere das unverschlüsselte Paket an einem privaten Ort.")
                .setPositiveButton("Exportieren",(d,i)->packagePicker(true))
                .setNegativeButton("Importieren",(d,i)->packagePicker(false))
                .setNeutralButton("Zurück",null).show();
    }
    private void packagePicker(boolean save){
        Intent pick=new Intent(save?Intent.ACTION_CREATE_DOCUMENT:Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE).setType(save?"application/zip":"*/*");
        if(save)pick.putExtra(Intent.EXTRA_TITLE,"Spurfalke-Sprueche-"+java.time.LocalDate.now()+".zip");
        try{startActivityForResult(pick,save?EXPORT_PACK:IMPORT_PACK);}
        catch(ActivityNotFoundException missing){note("Keine Dateiauswahl installiert.");}
    }
    private void transfer(Uri uri,boolean save,boolean replace){
        if(!"content".equals(uri.getScheme()) || !transferring.compareAndSet(false,true)){note("Übertragung nicht möglich.");return;}
        Context app=getApplicationContext();
        note(save?"Paket wird erstellt …":"Paket wird geprüft …");
        new Thread(()->{
            int count;
            try{
                if(save)try(java.io.OutputStream out=app.getContentResolver().openOutputStream(uri,"wt")){
                    count=VoicePack.write(app,out);
                }else try(java.io.InputStream in=app.getContentResolver().openInputStream(uri)){
                    count=VoicePack.read(app,in,replace);
                }
            }catch(Exception invalid){
                runOnUiThread(()->note(save?"Export fehlgeschlagen. Speicher und Aufnahmen prüfen.":"Import fehlgeschlagen. Bitte ein vollständiges Spurfalke-Sprachpaket wählen."));
                return;
            }finally{transferring.set(false);}
            runOnUiThread(()->{
                if(!save){DriveVoices.clear();VoicePlayer.stopAutomatic();}
                Toast.makeText(app,count+(save?" Einträge exportiert":" Einträge importiert"),Toast.LENGTH_LONG).show();
                if(!isFinishing() && !isDestroyed() && draft==null)library();
            });
        },"Sprachpaket").start();
    }
    @Override protected void onActivityResult(int request,int result,Intent data){
        super.onActivityResult(request,result,data);
        if((request==EXPORT_PACK || request==IMPORT_PACK) && result==RESULT_OK && data!=null && data.getData()!=null){
            Uri chosen=data.getData();
            if(request==EXPORT_PACK)transfer(chosen,true,false);
            else new DriveDialog(this).setTitle("Sprachpaket importieren")
                    .setMessage("Beide Optionen übernehmen die Spruch-Einstellungen. Ergänzen aktualisiert bekannte Einträge und behält deine übrigen Sprüche. Ersetzen entfernt alle bisherigen Einträge. Nur eigene oder vertraute Pakete verwenden.")
                    .setPositiveButton("Ergänzen",(d,i)->transfer(chosen,false,false))
                    .setNegativeButton("Ersetzen",(d,i)->new DriveDialog(this).setTitle("Bibliothek ersetzen?")
                            .setMessage("Nur Einträge aus dem Paket bleiben erhalten. Die ursprünglichen Dateien außerhalb der App bleiben unverändert.")
                            .setNegativeButton("Abbrechen",null).setPositiveButton("Ersetzen",(x,y)->transfer(chosen,false,true)).show())
                    .setNeutralButton("Abbrechen",null).show();
            return;
        }
        if(request!=PICK || result!=RESULT_OK || data==null || data.getData()==null)return;
        Uri uri=data.getData();VoiceLine target=draft;
        importing=true;
        new Thread(()->{
            String name="Eigene Aufnahme";
            try(Cursor c=getContentResolver().query(uri,new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)){
                if(c!=null && c.moveToFirst() && !c.isNull(0))name=c.getString(0);
            }catch(RuntimeException ignored){}
            String label=name;
            try{
                String filename=VoiceLine.copyAudio(this,uri);
                runOnUiThread(()->{
                    importing=false;
                    if(isDestroyed() || isFinishing() || draft!=target){VoiceLine.discard(this,filename);return;}
                    if(draft==null)draft=new VoiceLine();
                    VoiceLine.discard(this,draft.audio);draft.audio=filename;draft.name=label;
                    edit();
                });
            }catch(java.io.IOException | RuntimeException error){runOnUiThread(()->{
                importing=false;note("Bitte eine gültige Audiodatei bis 60 Sekunden und 12 MB wählen.");
            });}
        },"Voice-Import").start();
    }
    private void back(){
        if(draft==null){finish();return;}
        VoiceLine.discard(this,draft.audio);library();
    }
    @Override public void onBackPressed(){back();}
    @Override public void onSaveInstanceState(Bundle out){
        capture();
        if(draft!=null)out.putString("draft",draft.json().toString());
        super.onSaveInstanceState(out);
    }
    @Override public void onStop(){VoicePlayer.stopPreview();super.onStop();}
    @Override public void onDestroy(){
        stopProbe();
        if(isFinishing() && draft!=null)VoiceLine.discard(this,draft.audio);
        super.onDestroy();
    }
}
