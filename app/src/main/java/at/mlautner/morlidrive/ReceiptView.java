package at.mlautner.morlidrive;

import android.graphics.*;
import android.graphics.pdf.PdfRenderer;
import android.os.ParcelFileDescriptor;
import android.widget.*;
import java.io.*;
import java.util.*;
import javax.net.ssl.HttpsURLConnection;
import org.json.*;
import static at.mlautner.morlidrive.DriveUi.*;

/** Review prices against the first page of the original on this device. */
final class ReceiptView {
    private final MainActivity a;
    private final Store db;
    private final String scope,url;
    private final Runnable back;
    private final DriveUi ui;
    private final List<JSONObject> queue=new ArrayList<>();
    private final Set<Long> booked;
    private int index;
    ReceiptView(MainActivity a,Store db,FuelPrices prices,Runnable back){
        this.a=a;this.db=db;this.back=back;ui=new DriveUi(a);
        scope=FuelArchive.key(db);url=PaperJob.base(db);
        booked=prices.booked;
        for(JSONObject row:prices.archive)if(!prices.booked.contains(row.optLong("id")) && FuelSummary.group(row)==0)
            queue.add(row);
    }
    void single(JSONObject row){queue.clear();queue.add(row);show();}
    private boolean ready(){
        return !a.isFinishing() && !a.isDestroyed() && scope.equals(FuelArchive.key(db));
    }
    private static Bitmap decode(File file)throws IOException{
        try(FileInputStream in=new FileInputStream(file)){
            if(in.read()=='%'){
                try(ParcelFileDescriptor descriptor=ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY);
                    PdfRenderer pdf=new PdfRenderer(descriptor);PdfRenderer.Page page=pdf.openPage(0)){
                    double scale=2400d/Math.max(page.getWidth(),page.getHeight());
                    Bitmap image=Bitmap.createBitmap(Math.max(1,(int)(page.getWidth()*scale)),
                            Math.max(1,(int)(page.getHeight()*scale)),Bitmap.Config.ARGB_8888);
                    image.eraseColor(Color.WHITE);
                    page.render(image,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
                    return image;
                }
            }
        }
        BitmapFactory.Options opts=new BitmapFactory.Options();
        opts.inJustDecodeBounds=true;
        BitmapFactory.decodeFile(file.getPath(),opts);
        if(opts.outWidth<=0 || opts.outHeight<=0)throw new IOException();
        opts.inSampleSize=1;opts.inJustDecodeBounds=false;
        while(Math.max(opts.outWidth,opts.outHeight)/opts.inSampleSize>2800)opts.inSampleSize*=2;
        Bitmap image=BitmapFactory.decodeFile(file.getPath(),opts);
        if(image==null)throw new IOException();
        return image;
    }
    private Bitmap load(long id)throws Exception{
        if(id<=0)throw new IllegalArgumentException();
        String key=new ApiCredentials(a.getApplicationContext(),"paperless").load(url);
        if(key.isEmpty())throw new IOException();
        HttpsURLConnection http=(HttpsURLConnection)new java.net.URL(HomeLabApi.base(url)+
                "/api/documents/"+id+"/preview/").openConnection();
        http.setInstanceFollowRedirects(false);
        http.setConnectTimeout(10000);http.setReadTimeout(18000);
        http.setRequestProperty("Authorization","Token "+key);
        File file=File.createTempFile("bon-",".tmp",a.getCacheDir());
        try{
            if(http.getResponseCode()!=200)throw new IOException();
            try(InputStream input=http.getInputStream();FileOutputStream out=new FileOutputStream(file)){
                int n,total=0;
                byte[] buf=new byte[32768];
                while((n=input.read(buf))!=-1){
                    total+=n;
                    if(total>24*1024*1024)throw new IOException();
                    out.write(buf,0,n);
                }
            }
            return decode(file);
        }finally{
            http.disconnect();
            if(!file.delete())file.deleteOnExit();
        }
    }
    private void preview(ImageView picture,TextView status,long id){
        updateText(status,"Lade die erste Seite …");
        new Thread(()->{
            Bitmap result=null;
            for(int tries=0;tries<3 && result==null;tries++){
                try{result=load(id);}
                catch(Exception e){
                    try{Thread.sleep(750);}catch(InterruptedException stopped){return;}
                }
            }
            Bitmap image=result;
            a.runOnUiThread(()->{
                if(!ready() || !picture.isAttachedToWindow()){if(image!=null)image.recycle();return;}
                if(image==null){
                    updateText(status,"Vorschau fehlt · zum erneuten Laden antippen");
                    status.setOnClickListener(v->{status.setOnClickListener(null);preview(picture,status,id);});
                }else{
                    picture.setImageBitmap(image);
                    updateText(status,"Bon zum Vergrößern antippen · nur für den Preis");
                }
            });
        },"Paperless-Vorschau").start();
    }
    void show(){
        if(!ready() || !a.settingsAllowed())return;
        if(index>=queue.size()){back.run();return;}
        JSONObject row=queue.get(index);
        long id=row.optLong("id");
        LinearLayout box=ui.column();
        TextView status=ui.text("",13,MUTED);ui.add(box,status);
        ImageView picture=new ImageView(a);
        picture.setAdjustViewBounds(true);
        picture.setScaleType(ImageView.ScaleType.FIT_CENTER);
        int height=(int)(a.getResources().getDisplayMetrics().heightPixels*.36);
        box.addView(picture,-1,height);
        picture.setOnClickListener(v->{
            android.view.ViewGroup.LayoutParams lp=v.getLayoutParams();
            lp.height=lp.height==height?-2:height;
            v.setLayoutParams(lp);
        });
        picture.setOnLongClickListener(v->{picture.setRotation((picture.getRotation()+90)%360);return true;});
        LinearLayout options=ui.column();
        int[] kind={row.optInt("type")};
        Runnable[] redraw=new Runnable[1];
        redraw[0]=()->{
            options.removeAllViews();
            for(int i=0;i<6;i+=3){
                LinearLayout line=ui.row();
                for(int j=0;j<3;j++){
                    int choice=FuelArchive.GRADES[i+j];
                    Button b=ui.button(FuelArchive.NAMES[choice],BLUE,kind[0]==choice,()->{kind[0]=choice;redraw[0].run();});
                    b.setTextSize(13);b.setMaxLines(2);
                    line.addView(b,new LinearLayout.LayoutParams(0,-2,1));
                }
                ui.add(options,line);
            }
        };
        redraw[0].run();
        ui.add(box,options);
        LinearLayout fields=ui.row(),one=ui.column(),two=ui.column();
        fields.addView(one,new LinearLayout.LayoutParams(0,-2,1));
        fields.addView(two,new LinearLayout.LayoutParams(0,-2,1));
        EditText litres=ui.field(one,"Liter","l",row.has("liters")?Logbook.fmt("%.3f",row.optDouble("liters")):"",8194);
        EditText total=ui.field(two,"Nur Kraftstoff in €","€",row.has("total")?Logbook.fmt("%.2f",row.optDouble("total")):"",8194);
        litres.setEnabled(!booked.contains(id));total.setEnabled(!booked.contains(id));
        ui.add(box,fields);
        EditText date=ui.field(box,"Belegdatum","JJJJ-MM-TT",row.optLong("time")>0?
                java.time.Instant.ofEpochMilli(row.optLong("time")).atZone(java.time.ZoneId.systemDefault()).toLocalDate().toString():"",20);
        TextView calc=ui.text("Sorte und Beträge mit dem Bon vergleichen",14,AMBER);
        ui.add(box,calc);
        android.text.TextWatcher watcher=new android.text.TextWatcher(){
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void onTextChanged(CharSequence s,int start,int before,int count){}
            public void afterTextChanged(android.text.Editable s){
                try{updateText(calc,CarCosts.euros(FuelModule.number(total)/FuelModule.number(litres),3)+" / l");}
                catch(IllegalArgumentException ex){updateText(calc,"Liter und Betrag eingeben");}
            }
        };
        litres.addTextChangedListener(watcher);total.addTextChangedListener(watcher);
        LinearLayout actions=ui.row();
        actions.addView(ui.button("Überspringen",MUTED,false,()->{index++;show();}),new LinearLayout.LayoutParams(0,-2,1));
        actions.addView(ui.button("Übernehmen",GREEN,false,()->{
            if(!ready() || !a.settingsAllowed())return;
            try{
                String iso=FuelModule.value(date);
                long time=FuelArchive.day(iso);
                if(iso.length()!=10 || time<=0 || time>=java.time.LocalDate.now().plusDays(1).atStartOfDay(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()){
                    date.setError("Datum prüfen");return;
                }
                if(kind[0]<3 || kind[0]>8)throw new IllegalArgumentException();
                FuelArchive.confirm(db,id,kind[0],FuelModule.number(litres),FuelModule.number(total),time);
                index++;show();
            }catch(IllegalArgumentException|JSONException ex){calc.setText(R.string.price_fields_error);}
        }),new LinearLayout.LayoutParams(0,-2,1));
        ui.add(box,actions);
        if(!booked.contains(id))ui.action(box,"Kein Tankbon",MUTED,()->{
            if(!ready() || !a.settingsAllowed())return;
            try{FuelArchive.confirm(db,id,FuelArchive.OTHER,0,0);index++;show();}
            catch(JSONException e){a.toast("Zuordnung fehlgeschlagen");}
        });
        a.showFuel("Bon "+(index+1)+"/"+queue.size()+" · #"+id,box,back);
        preview(picture,status,id);
    }
}
