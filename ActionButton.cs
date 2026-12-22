using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
namespace APlus;

sealed class ActionButton(Action action):Border
{
    protected override AutomationPeer OnCreateAutomationPeer()=>new Peer(this);
    protected override void OnKeyDown(KeyEventArgs e){
        if(e.Key is Key.Enter or Key.Space){
            e.Handled=true;if(!e.IsRepeat)Run(action);
        }else if(e.Key is Key.Left or Key.Right){
            e.Handled=MoveFocus(new TraversalRequest(e.Key==Key.Left?FocusNavigationDirection.Left:FocusNavigationDirection.Right));
        }else base.OnKeyDown(e);
    }
    void Invoke()=>Dispatcher.BeginInvoke(()=>{if(IsEnabled)Run(action);});
    sealed class Peer(ActionButton b):FrameworkElementAutomationPeer(b),IInvokeProvider
    {
        protected override string GetClassNameCore()=>"Button";
        protected override AutomationControlType GetAutomationControlTypeCore()=>AutomationControlType.Button;
        public override object? GetPattern(PatternInterface p)=>p==PatternInterface.Invoke?this:base.GetPattern(p);
        public void Invoke()=>b.Invoke();
    }
}
