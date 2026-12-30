namespace APlus;

// All geometry is in device-independent units relative to the same panel.
// Only realized rows participate: a gap is an insertion point, not the end
// of a potentially very long virtualized column.
static class CardDrop
{
    internal static int Column(double x,double y,double width,double height,int count)
    {
        if(count==0||width<=0||height<=0||x<0||x>width||y<0||y>height)return -1;
        return Math.Min(count-1,(int)(x*count/width));
    }

    internal static (int index,double line) Insertion(double y,double height,IEnumerable<(int index,double top,double bottom)> rows)
    {
        (int index,double line) slot=(-1,0);
        foreach(var row in rows){
            if(row.bottom<=0||row.top>=height)continue;
            if(y<(row.top+row.bottom)/2)
                return (row.index,slot.index<0?row.top:(slot.line+row.top)/2);
            slot=(row.index+1,row.bottom);
        }
        return slot;
    }

    internal static (int target,bool after) Neighbor(int[] ids,int source,int index)
    {
        if(index<0||index>ids.Length||ids.Length==0||
            index<ids.Length&&ids[index]==source||index>0&&ids[index-1]==source)return (0,false);
        return index==ids.Length?(ids[^1],true):(ids[index],false);
    }

    internal static int Edge(double position,double extent,double margin)
    {
        if(position<0||position>extent)return 0;
        margin=Math.Min(margin,extent/3);
        return position<margin?-1:position>extent-margin?1:0;
    }
}
