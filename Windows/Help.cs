using System.Windows.Media.Animation;
using System.Windows.Shapes;

namespace APlus;

static class Help
{
    static readonly O guide = ReadGuide();
    static O ReadGuide()
    {
        using var input = typeof(Help).Assembly.GetManifestResourceStream("APlus.Help.json")!;
        var content = JsonNode.Parse(input)!.AsObject();
        if (!content.S("feedbackURL").StartsWith("https://sharetronic.feishu.cn/share/base/", StringComparison.Ordinal))
            throw new InvalidDataException("反馈问卷地址无效。");
        return content;
    }

    internal static void Feedback() => FeedbackForm.Create(guide.S("feedbackURL")).ShowDialog();

    static string Local(string s) => s.Replace("在「AI 协作」菜单安装或检查本机 Agent 工具。","在首页「AI 协作与命令行」中安装本机命令与技能。")
        .Replace("⌘↩","Ctrl+回车").Replace("按住 ⌘","按住 Ctrl").Replace("⌘","Ctrl+").Replace("⌥ 加","Alt 加").Replace("⌥","Alt+");

    internal static void Show(bool intro = false) => CreateWindow(intro).ShowDialog();

    internal static Window CreateWindow(bool intro)
    {
        var w = Dialog("使用帮助", 760);
        var host = new DockPanel { Margin = new(16) };
        w.Content = host;
        var footer = host.Add(new DockPanel { Margin = new(0,14,0,0) }, Dock.Bottom);
        footer.Add(Btn("完成",w.Close,"",1), Dock.Right);
        footer.Add(Btn("问题反馈",Feedback,"\uE8BD",2,"提交反馈、附上诊断日志或打开免登录问卷"), Dock.Right);
        var replay = footer.Add(Btn("体验 AI 回放",()=>{w.Close();Editor.ReplayWindow();},"\uE768",3), Dock.Right);
        var version = typeof(Help).Assembly.GetName().Version!.ToString(3);
        footer.Add(Text("APlus Project  "+version+"    ·    Windows",12,Sub));
        var nav = host.Add(new DockPanel { Width=177, Margin=new(0,0,18,0) });
        nav.Add(Text("搜索帮助",12,Sub),Dock.Top).Margin=new(3,0,0,4);
        var search = nav.Add(Input(""), Dock.Top);
        search.ToolTip = "搜索帮助";
        System.Windows.Automation.AutomationProperties.SetName(search,"搜索帮助");
        search.Height=31;
        var topics = new StackPanel { Margin=new(0,10,0,0) };
        nav.Add(new ScrollViewer { Content=topics,VerticalScrollBarVisibility=ScrollBarVisibility.Auto });
        var article = new StackPanel { Margin=new(13,1,8,0) };
        var scroll = host.Add(new ScrollViewer { Content=article,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,Height=Math.Min(394,w.MaxHeight-122) });
        var rows = guide.List("topics").ToList();
        O? selected = intro ? rows.First(t=>t.B("demo")) : rows[0];
        void Refresh()
        {
            topics.Children.Clear();
            article.Children.Clear();
            scroll.ScrollToTop();
            string query=search.Text.Trim();
            var matches=rows.Where(t=>Local(string.Join("\n",t.S("title"),t.S("question"),t.S("tip"),string.Join("\n",t.Arr("steps"))))
                .Contains(query,StringComparison.OrdinalIgnoreCase)).ToList();
            if (selected == null || !matches.Contains(selected)) selected = matches.FirstOrDefault();
            foreach (var topic in matches)
            {
                var button=topics.Add(Btn(topic.S("title"),()=>{selected=topic;Refresh();},"",topic==selected ? 2:0));
                button.Margin=new(0,1,4,1);
                button.Height=34;
                ((StackPanel)button.Child).HorizontalAlignment=HorizontalAlignment.Left;
            }
            bool demo=selected.B("demo");
            replay.Visibility=demo ? Visibility.Visible:Visibility.Collapsed;
            var top=article.Add(new DockPanel { Margin=new(0,0,0,16) });
            if (demo && SystemParameters.ClientAreaAnimation) top.Add(Btn("再看一次",Refresh,"\uE72C"), Dock.Right);
            top.Add(Text(selected.S("question","没找到相关帮助"),18,Ink,true));
            if (demo) article.Add(Timeline());
            int i=0;
            foreach (var step in selected.Arr("steps"))
            {
                var line=article.Add(new DockPanel { Margin=new(0,0,0,16) });
                var number=line.Add(Text((++i).ToString(),14,Blue,true));
                number.Width=28; number.VerticalAlignment=VerticalAlignment.Top;
                var text=line.Add(Text(Local(step!.ToString()),13.5));
                text.TextWrapping=TextWrapping.Wrap;
                text.LineHeight=21;
            }
            var tip=article.Add(Text(Local(selected.S("tip","试试「导入」「工期」或「撤销」，也可以点下方的「问题反馈」。")),12.5,Sub));
            tip.TextWrapping=TextWrapping.Wrap;
            tip.LineHeight=19;
        }
        search.TextChanged+=(_,_)=>{selected=null;Refresh();};
        w.Loaded+=(_,_)=>{ if (w.ShowActivated) search.Focus(); };
        w.KeyDown+=(_,e)=>{if(e.Key==Key.Escape)w.Close();};
        Refresh();
        return w;
    }

    static Viewbox Timeline()
    {
        var chart=new Canvas { Width=476, Height=157, Background=Paper };
        System.Windows.Automation.AutomationProperties.SetName(chart,"试排示例。样机制作从四天缩短到两天，交付从第七个工作日提前到第五个工作日。");
        T Place<T>(T element,double x,double y) where T:FrameworkElement
        {
            Canvas.SetLeft(element,x);
            Canvas.SetTop(element,y);
            return chart.Add(element);
        }
        void Move(FrameworkElement shape,DependencyProperty property,double from,double to,double start)
        {
            shape.SetValue(property,SystemParameters.ClientAreaAnimation ? from:to);
            if (SystemParameters.ClientAreaAnimation)
                shape.BeginAnimation(property,new DoubleAnimation(from,to,TimeSpan.FromSeconds(.95)){
                    BeginTime=TimeSpan.FromSeconds(start),EasingFunction=new CubicEase { EasingMode=EasingMode.EaseInOut }
                });
        }
        Rectangle Bar(double x,double y,double width,Brush color) =>
            Place(new Rectangle { Width=width,Height=14,Fill=color,RadiusX=4,RadiusY=4 },x,y);
        Place(new Border{Background=Light,Width=460,Height=31,CornerRadius=new(6)},8,8);
        Place(Text("把样机制作从 4 天改成 2 天，先试排，看看能提前多久。",12.5,Blue,true),18,14);
        for(int i=0;i<7;i++) Place(Text("第 "+(i+1)+" 天",11,Sub),114+i*49,43);
        Place(Text("样机制作"),16,65); Place(Text("联调测试"),16,93); Place(Text("交付"),16,121);
        Bar(110,69,192,Rule); Bar(306,97,94,Rule);
        var first=Bar(110,69,192,Primary);
        var second=Bar(306,97,94,Done);
        Place(Text("◆",16,Split),418,120);
        var end=Place(Text("◆",16,Blue),418,120);
        var result=Place(Text("提前 2 天",12,Done,true),343,123);
        chart.Loaded+=(_,_)=>{
            Move(first,FrameworkElement.WidthProperty,192,94,1.1);
            Move(second,Canvas.LeftProperty,306,208,1.85);
            Move(end,Canvas.LeftProperty,418,320,2.6);
            Move(result,UIElement.OpacityProperty,0,1,3);
        };
        return new Viewbox { Child=chart,Stretch=Stretch.Uniform,MaxHeight=157,Margin=new(0,0,0,14) };
    }
}
