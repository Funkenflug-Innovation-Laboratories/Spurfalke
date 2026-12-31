package at.mlautner.morlidrive;

/** Experimental only. Neither input can supply a measured PID or change range. */
final class TankComparison {
    final double litres,percent,estimate;
    final boolean live;
    private TankComparison(double litres,double capacity,double estimate,boolean live){
        this.litres=litres;
        this.percent=100*(litres/capacity);
        this.estimate=estimate>=0 && estimate<=100?estimate:Double.NaN;
        this.live=live;
    }

    static TankComparison of(int raw,double reference,double capacity,double estimate){
        if(!(capacity>0 && capacity<=2000))return null;
        boolean live=raw>0 && raw<65535 && raw/1000d<=capacity;
        double litres=live?raw/1000d:reference;
        if(!(litres>0 && litres<=capacity))return null;
        return new TankComparison(litres,capacity,estimate,live);
    }

    String compact(){
        return (live?"Test ":"Ref. ")+Garage.fmt("%.1f %%",percent);
    }

    String summary(){
        String s=(live?"VW-Test · ml unbestätigt":"Feste Referenz · manuell")+
                Garage.fmt("\n%.1f l = %.1f %%",litres,percent);
        if(Double.isFinite(estimate))
            s+=Garage.fmt("\nSchätzung ≈ %.1f %%\nDifferenz %+.1f Prozentpunkte",estimate,percent-estimate);
        else s+="\nSchätzung fehlt";
        return s;
    }
}
