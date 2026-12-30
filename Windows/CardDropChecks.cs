namespace APlus;

// No Windows desktop, file or engine dependency. The same cases can be run
// under a plain .NET console host as well as the WPF regression suite.
static class CardDropChecks
{
    internal static void Verify(Action<bool,string> pass)
    {
        int cases=0;
        foreach(double dpi in new[]{1,1.25,1.5,1.75,2,2.25}){
            double Dip(double v)=>Math.Round(v*dpi)/dpi;
            double width=Dip(1079.5),height=Dip(579.5);
            foreach(int count in new[]{1,3,4,7,12}){
                for(int i=0;i<count;i++){
                    double left=i*width/count,right=(i+1)*width/count;
                    foreach(double x in new[]{left+.01,left+5,(left+right)/2,right-5,right-.01}){
                        foreach(double y in new[]{0,2,39,height/2,height-4,height}){
                            if(CardDrop.Column(x,y,width,height,count)!=i)throw new Exception("Wrong lane including the margins");
                            cases++;
                        }
                    }
                }
                if(CardDrop.Column(-1,2,width,height,count)!=-1||CardDrop.Column(width,3,width,height,count)!=count-1||
                   CardDrop.Column(width+1,2,width,height,count)!=-1||CardDrop.Column(4,height+1,width,height,count)!=-1||
                   CardDrop.Column(4,-1,width,height,count)!=-1)throw new Exception("Outside must not snap into a lane");
            }
            foreach(int first in new[]{0,5,19994}){
                var rows=Enumerable.Range(first,6).Select(i=>(index:i,top:Dip((i-first)*144.0),bottom:Dip((i-first)*144.0+134))).ToArray();
                foreach(double y in new[]{-38,0,1,66,68,103,133,135,139,143.5,144,145,183,280,426,488,572,594}){
                    int next=first+rows.Count(r=>r.top<height&&y>=(r.top+r.bottom)/2);
                    var slot=CardDrop.Insertion(y,height,rows);
                    if(slot.index!=next)throw new Exception($"Expected row {next}, got {slot.index} at {y}");
                    cases++;
                }
            }
        }
        pass(cases>5000,"Card drop geometry covers "+cases+" header, margin, fractional scale, gap and scrolled-row hits");
        int[] ids=[8,14,5,3];
        pass(CardDrop.Neighbor(ids,5,0)==(8,false)&&CardDrop.Neighbor(ids,5,1)==(14,false)&&
            CardDrop.Neighbor(ids,5,4)==(3,true),"Insert above, between or after the last visible task using task IDs");
        pass(CardDrop.Neighbor(ids,5,2)==default&&CardDrop.Neighbor(ids,5,3)==default&&
            CardDrop.Neighbor(ids,5,-1)==default&&CardDrop.Neighbor([],5,0)==default,
            "Both sides of the dragged task and a missing target are no-ops");
        pass(CardDrop.Edge(1,60,36)==-1&&CardDrop.Edge(30,60,36)==0&&CardDrop.Edge(59,60,36)==1&&
            CardDrop.Edge(61,60,36)==0,"Scroll bands leave a neutral area even in short paired panes");
    }
}
