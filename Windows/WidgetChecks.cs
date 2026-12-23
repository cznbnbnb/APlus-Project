using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls.Primitives;
using Calendar = System.Windows.Controls.Calendar;

namespace APlus;
static partial class Checks
{
    static void WidgetChecks(string dir,Action<bool,string> pass)
    {
        static T Part<T>(Control element,string name) where T:class =>
            element.Template.FindName(name,element) as T ?? throw new Exception("Missing "+name);
        void Capture(FrameworkElement view,string name)
        {
            view.UpdateLayout();
            var img=new RenderTargetBitmap((int)view.ActualWidth,(int)view.ActualHeight,96,96,PixelFormats.Pbgra32);
            img.Render(view);
            var enc=new PngBitmapEncoder();enc.Frames.Add(BitmapFrame.Create(img));
            using var output=File.Create(Path.Combine(dir,name+".png"));enc.Save(output);
        }
        bool original=Dark;
        try {
            foreach(bool dark in new[]{false,true}) {
                Dark=dark;
                string theme=dark?"dark":"light";
                var window=Dialog("筛选与排期",414);
                try {
                    var panel=new StackPanel {Margin=new(18)};window.Content=panel;
                    var line=panel.Add(Row());
                    var check=line.Add(new CheckBox{Content="全部任务",IsThreeState=true,IsChecked=null});
                    line.Add(new CheckBox{Content="进行中",IsChecked=true,Margin=new(10,0,10,0)});
                    line.Add(new CheckBox{Content="已完成"});
                    line.Add(new CheckBox{Content="已归档",IsEnabled=false,Margin=new(10,0,0,0)});
                    var controls=panel.Add(Row());controls.Margin=new(0,12,0,12);
                    var combo=controls.Add(new ComboBox{Width=186,ItemsSource=Enumerable.Range(1,48).Select(i=>"项目组 "+i).ToArray(),SelectedIndex=3});
                    var date=controls.Add(new DatePicker{SelectedDate=new(2026,12,10),Width=172,Margin=new(12,0,0,0)});
                    var tasks=new StackPanel {Width=680};
                    foreach(int n in Enumerable.Range(1,60))
                        tasks.Add(new CheckBox{Content="任务 "+n,IsChecked=n%2==0,Margin=new(0,2,0,2)});
                    var view=panel.Add(new ScrollViewer{Content=tasks,Height=148,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
                        HorizontalScrollBarVisibility=ScrollBarVisibility.Auto});
                    var slider=panel.Add(new Slider {Value=3,Maximum=7,IsMoveToPointEnabled=true,Margin=new(0,14,0,0)});
                    window.Show();window.UpdateLayout();
                    var toggle=(IToggleProvider)UIElementAutomationPeer.CreatePeerForElement(check)!.GetPattern(PatternInterface.Toggle)!;
                    toggle.Toggle();pass(check.IsChecked==false,theme+" mixed check box clears");
                    toggle.Toggle();pass(check.IsChecked==true,theme+" check box selects");
                    toggle.Toggle();pass(check.IsChecked==null,theme+" check box returns to mixed");
                    var v=Part<ScrollBar>(view,"PART_VerticalScrollBar");
                    var h=Part<ScrollBar>(view,"PART_HorizontalScrollBar");
                    var vertical=Part<Track>(v,"PART_Track");var horizontal=Part<Track>(h,"PART_Track");
                    pass(vertical.Thumb.ActualHeight>=23 && horizontal.Thumb.ActualWidth>=23 &&
                         vertical.IsDirectionReversed && !horizontal.IsDirectionReversed,theme+" functional vertical and horizontal grips");
                    ScrollBar.PageDownCommand.Execute(null,v);ScrollBar.PageRightCommand.Execute(null,h);view.UpdateLayout();
                    pass(view.VerticalOffset>0 && view.HorizontalOffset>0,theme+" scroll bar page commands");
                    void Drag(Track bar,double dx,double dy){
                        var thumb=bar.Thumb;
                        thumb.RaiseEvent(new DragStartedEventArgs(0,0){RoutedEvent=Thumb.DragStartedEvent});
                        thumb.RaiseEvent(new DragDeltaEventArgs(dx,dy){RoutedEvent=Thumb.DragDeltaEvent});
                        thumb.RaiseEvent(new DragCompletedEventArgs(dx,dy,false){RoutedEvent=Thumb.DragCompletedEvent});
                        window.UpdateLayout();
                    }
                    var prior=view.VerticalOffset;
                    Drag(vertical,0,14);
                    pass(view.VerticalOffset>prior,theme+" drag vertical grip");
                    var right=view.HorizontalOffset;
                    Drag(horizontal,-40,0);
                    pass(view.HorizontalOffset<right,theme+" drag horizontal grip");
                    view.ScrollToLeftEnd();view.UpdateLayout();
                    var track=Part<Track>(slider,"PART_Track");
                    Slider.IncreaseLarge.Execute(null,slider);
                    pass(slider.Value>3 && track.Thumb.ActualWidth>=14,theme+" scrubber responds to keyboard command");
                    var before=slider.Value;Drag(track,-44,0);
                    pass(slider.Value<before,theme+" drag replay scrubber backwards");
                    Capture(window,"widgets-"+theme);
                    combo.IsDropDownOpen=true;combo.UpdateLayout();
                    var popup=Part<Popup>(combo,"PART_Popup");
                    var list=(FrameworkElement)popup.Child;list.UpdateLayout();
                    pass(popup.IsOpen && list.ActualWidth>=combo.ActualWidth && list.ActualHeight<=combo.MaxDropDownHeight+7,
                        theme+" long choice list is scrollable and sized to field");
                    Capture(list,"choices-"+theme);
                    var peer=UIElementAutomationPeer.CreatePeerForElement(combo)!;
                    var choice=peer.GetChildren().Single(c=>c.GetName()=="项目组 7");
                    var select=(ISelectionItemProvider)choice.GetPattern(PatternInterface.SelectionItem)!;
                    select.Select();combo.IsDropDownOpen=false;
                    pass(combo.SelectedIndex==6,theme+" selection through popup item");
                    date.IsDropDownOpen=true;date.UpdateLayout();
                    var calendar=(Calendar)Part<Popup>(date,"PART_Popup").Child;calendar.UpdateLayout();
                    calendar.DisplayMode=CalendarMode.Year;calendar.UpdateLayout();
                    var pane=(CalendarItem)calendar.Template.FindName("PART_CalendarItem",calendar);
                    pass(Part<Grid>(pane,"PART_YearView").IsVisible && !Part<Grid>(pane,"PART_MonthView").IsVisible,theme+" calendar month navigation");
                    calendar.DisplayMode=CalendarMode.Month;calendar.UpdateLayout();
                    Capture(calendar,"dates-"+theme);
                    calendar.SelectedDate=new DateTime(2026,12,18);date.IsDropDownOpen=false;
                    pass(date.SelectedDate==new DateTime(2026,12,18),theme+" date popup commits selection");
                } finally { window.Close(); }
            }
        } finally { Dark=original; }
    }
}
