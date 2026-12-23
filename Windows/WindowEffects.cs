using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Shell;

namespace APlus;

static partial class UI
{
    const int DarkFrame=20, CornerPreference=33, BackdropType=38;
    [DllImport("dwmapi.dll")]
    static extern int DwmSetWindowAttribute(IntPtr window,int attribute,ref int value,int size);

    static void StyleDialog(Window window)
    {
        if (SystemParameters.HighContrast) return;
        var rail=Rail.Color;
        var paper=Paper.Color;
        var edge=Rule.Color;
        var metrics=Design.Layout.WindowsDialog;
        var chrome=new WindowChrome {
            CaptionHeight=metrics.CaptionHeight, UseAeroCaptionButtons=false, CornerRadius=new(metrics.CornerRadius),
            GlassFrameThickness=new(0), ResizeBorderThickness=new(0)
        };
        // Extending glass over a native caption also paints DWM's caption buttons.
        // Keep the drag area and resize hit testing, with one title bar owned by WPF.
        window.WindowStyle=WindowStyle.None;
        WindowChrome.SetWindowChrome(window,chrome);
        window.Template=(ControlTemplate)templates["DialogFrame"];
        window.UseLayoutRounding=true;
        window.Resources["DialogTint"]=Rail;
        window.Resources["DialogEdge"]=Rule;
        window.Resources["DialogSurface"]=Paper;
        window.SourceInitialized+=(_,_)=>{
            if (window.ResizeMode is ResizeMode.CanResize or ResizeMode.CanResizeWithGrip)
                chrome.ResizeBorderThickness=new(metrics.ResizeBorder);
            var handle=new WindowInteropHelper(window).Handle;
            bool Apply(int attr,int value)=>DwmSetWindowAttribute(handle,attr,ref value,sizeof(int))==0;
            Apply(DarkFrame,Dark?1:0);
            Apply(CornerPreference,2);
            if (!OperatingSystem.IsWindowsVersionAtLeast(10,0,22621) || SystemParameters.IsRemoteSession ||
                (RenderCapability.Tier>>16)<2) return;
            try {
                if (Microsoft.Win32.Registry.GetValue(
                    @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                    "EnableTransparency",1) is 0) return;
            } catch (Exception ex) when (ex is System.Security.SecurityException or UnauthorizedAccessException or IOException) { return; }
            // DWM transient backdrop (acrylic). Keep text and controls on a denser surface.
            if (!Apply(BackdropType,3)) return;
            chrome.GlassFrameThickness=new(-1);
            window.Background=Brushes.Transparent;
            static Brush Tint(Color c,byte a)=>new SolidColorBrush(Color.FromArgb(a,c.R,c.G,c.B));
            window.Resources["DialogTint"]=Tint(rail,Dark?(byte)126:(byte)142);
            window.Resources["DialogEdge"]=Tint(edge,172);
            window.Resources["DialogSurface"]=Tint(paper,220);
        };
        window.Loaded+=(_,_)=>{
            if(window.Template.FindName("CloseDialog",window) is Button button)
                button.Click+=(_,_)=>SystemCommands.CloseWindow(window);
        };
    }

    static bool Notice(string message,bool confirm)
    {
        var w=Dialog(confirm?"确认操作":"APlus Project",432);
        var body=new DockPanel { Margin=new(22,20,22,18) };
        w.Content=body;
        var footer=body.Add(Row(),Dock.Bottom);
        footer.HorizontalAlignment=HorizontalAlignment.Right;
        footer.Margin=new(0,20,0,0);
        Border? cancel=null;
        if(confirm)cancel=footer.Add(Btn("取消",()=>w.DialogResult=false,"",3));
        var accept=footer.Add(Btn(confirm?"确认":"知道了",()=>w.DialogResult=true,"",1));
        accept.MinWidth=78;
        if(cancel!=null){cancel.MinWidth=78;accept.Margin=new(9,0,0,0);}
        var text=Text(message,14);
        text.TextTrimming=TextTrimming.None;text.TextWrapping=TextWrapping.Wrap;text.LineHeight=23;
        body.Add(new ScrollViewer { Content=text, MaxHeight=w.MaxHeight*.56,VerticalScrollBarVisibility=ScrollBarVisibility.Auto });
        w.Loaded+=(_,_)=>(cancel??accept).Focus();
        w.KeyDown+=(_,e)=>{if(e.Key==Key.Escape)w.DialogResult=false;};
        return w.ShowDialog()==true;
    }
}
