using System.Windows.Controls.Primitives;
namespace APlus;

sealed partial class Shell
{
    // Enter starts the familiar schedule. Only a completed choice can create a tab.
    internal static (string kind,bool sample)? PickProject()
    {
        var window=Dialog("新建项目",610);
        var body=new StackPanel{Margin=new(22,18,22,17)};
        window.Content=body;
        body.Add(Text("选择一种开始方式",16,Ink,true));
        var options=body.Add(new UniformGrid{Columns=2,Margin=new(-7,17,-7,17)});
        (string,bool)? result=null;
        void Choose(string kind,bool sample=false) {result=(kind,sample);window.DialogResult=true;}
        foreach(var kind in new[]{"waterfall","agile"}) {
            bool schedule=kind=="waterfall";
            string name=schedule?"瀑布计划":"敏捷看板";
            string help=schedule?"左侧填任务，右侧拖动甘特条调整日期":"先记下待办，拖动卡片更新进展";
            var button=options.Add(Btn(name,()=>Choose(kind),"",3,help));
            button.Margin=new(7,0,7,0);button.Padding=new(12);button.Height=Design.Layout.Kanban.PickerTile[1];button.CornerRadius=new(12);
            var tile=new StackPanel();button.Child=tile;
            var illustration=tile.Add(new Border{CornerRadius=new(8),Height=91,Background=schedule?Light:C(0xe4f7f2,0x1e3b37)});
            var drawing=new Canvas{Width=246,Height=91};
            illustration.Child=new Viewbox{Child=drawing,Stretch=Stretch.Uniform};
            void Block(double x,double y,double w,double h,Brush color,double radius=3){
                var b=drawing.Add(new Border{Width=w,Height=h,Background=color,CornerRadius=new(radius)});
                Canvas.SetLeft(b,x);Canvas.SetTop(b,y);
            }
            if(schedule){
                Block(9,10,73,71,Paper,4);
                for(int i=0;i<3;i++){
                    Block(17,20+i*23,7,6,i==0?Done:Split,2);
                    Block(31,21+i*23,42-i*6,4,Sub,2);
                }
                for(int i=0;i<6;i++)Block(90+i*28,12,1,67,Split);
                for(int i=0;i<3;i++){
                    int x=97+i*42,y=17+i*23;
                    Block(x,y,i==2?47:36,11,i==1?C(0x749bf9,0x648eee):Blue,4);
                    if(i<2){Block(x+36,y+5,11,1.5,Blue);Block(x+46,y+5,1.5,17,Blue);}
                }
            }else{
                for(int i=0;i<3;i++){
                    int x=14+i*75;var color=i==0?Sub:i==1?Blue:Done;
                    Block(x,11,32,5,color);
                    for(int j=0;j<(i==1?1:2);j++){
                        int y=22+29*j;
                        Block(x,y,67,24,Paper,4);Block(x+6,y+6,42-j*12,3,Sub);Block(x+6,y+14,17,4,color);
                    }
                }
            }
            var label=tile.Add(new DockPanel{Margin=new(6,9,6,2)});
            label.Add(Text("→",17,schedule?Blue:Done,true),Dock.Right);
            label.Add(Text(name,16,Ink,true));
            tile.Add(Text(schedule?"适合有明确交期的项目":"适合需求常变的小步迭代",12.5)).Margin=new(6,0,0,0);
            tile.Add(Text(help,11.5,Sub)).Margin=new(6,3,0,0);
        }
        var footer=body.Add(new DockPanel());
        footer.Add(Btn("取消",()=>window.DialogResult=false,"",3),Dock.Right);
        footer.Add(Btn("试用示例看板",()=>Choose("agile",true),"",2),Dock.Right);
        footer.Add(Text("两种项目都能切换视图，也能自由组合。",12,Sub));
        window.Loaded+=(_,_)=>options.Children[0].Focus();
        window.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Escape){e.Handled=true;window.DialogResult=false;}
            else if(e.Key==Key.Enter && Keyboard.FocusedElement is not ActionButton){e.Handled=true;Choose("waterfall");}
        };
        return window.ShowDialog()==true?result:null;
    }
}
