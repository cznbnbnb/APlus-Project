namespace APlus;

// The source is checked against AppKit by Tools/sync.py and embedded at build
// time. A published or portable app never needs access to the source tree.
static class Design
{
    internal record Column(string Key,string Label,int Width);
    internal record Connector(double Normal,double Critical,double Related,double Hover);
    internal record DialogMetrics(double CaptionHeight,double ResizeBorder,double CornerRadius);
    internal record BoardMetrics(double ColumnGap,double CardHeight,double CardGap,double HeaderHeight,double[] PickerTile);
    internal record ViewWidths(double Small,double Compact,double Regular);
    internal record WorkspaceMetrics(ViewWidths WindowsViewWidths);
    internal record Geometry(Dictionary<string,int> RowHeight,int ColumnHeading,int FullDateWidth,Connector Connector,
        DialogMetrics WindowsDialog,double MilestoneDayWidth,BoardMetrics Kanban,WorkspaceMetrics Workspace);
    internal record Dependency(double StrokeSeconds,double LevelDelaySeconds,double ArrowStart,double ArrowEnd);
    internal record Front(double WidthFraction,double MaxWidth,double LightWidthFactor,double EdgeHeight);
    internal record ReplayDetail(int ParticleLimit,double SlowFrameSeconds,int SlowFrameCount,double LightFrameSeconds);
    internal record MarkMetrics(double LegendHeight,double RowOpacity,double EdgeWidth);
    internal record Animation(double BirthSeconds,double DeathSeconds,double DustEnd,double CloseStart,
        Front BirthFront,Dependency Dependency,double[] PlaybackRates,ReplayDetail WindowsReplay,MarkMetrics ReplayMarks);
    record Swatch(string Light,string Dark);
    record Spec(Dictionary<string,Swatch> Colors,Column[] Columns,Geometry Geometry,Animation Motion);

    static readonly Dictionary<string,(int light,int dark)> palette;
    internal static readonly Column[] Columns;
    internal static readonly Geometry Layout;
    internal static readonly Animation Motion;

    static Design()
    {
        using var source=typeof(Design).Assembly.GetManifestResourceStream("APlus.Design.json")!;
        var spec=JsonSerializer.Deserialize<Spec>(source,new JsonSerializerOptions{PropertyNamingPolicy=JsonNamingPolicy.CamelCase})!;
        Columns=spec.Columns;
        Layout=spec.Geometry;
        Motion=spec.Motion;
        palette=spec.Colors.ToDictionary(p=>p.Key,p=>(Convert.ToInt32(p.Value.Light[1..],16),Convert.ToInt32(p.Value.Dark[1..],16)));
    }

    internal static SolidColorBrush Color(string name)
    {
        var (light,dark)=palette[name];
        return C(light,dark);
    }
    internal static bool HasColor(string name)=>palette.ContainsKey(name);
}
