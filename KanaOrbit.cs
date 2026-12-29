using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Media;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Automation.Text;
using System.Windows.Forms;

// Window, caret tracking and input. See Kana.cs for the tables, Wheel.cs for drawing, Menu.cs for the tray.
partial class KanaOrbit:Form {
 [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
 [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr context);
 [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(Point p,uint flags);
 [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr monitor,int type,out uint x,out uint y);
 [DllImport("user32.dll")] static extern bool SystemParametersInfo(uint action,uint p,out int value,uint f);
 [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr w,int id,uint mod,uint key);
 [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr w,int id);
 [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] static extern uint SendInput(uint n,INPUT[] a,int size);
 [StructLayout(LayoutKind.Explicit,Size=40)] struct INPUT{
  [FieldOffset(0)] public uint type;
  [FieldOffset(8)] public ushort key;
  [FieldOffset(10)] public ushort scan;
  [FieldOffset(12)] public uint flags;
 }
 [StructLayout(LayoutKind.Sequential)] struct GUI {public int cb,flags;public IntPtr active,focus,capture,menu,move,caret;public int left,top,right,bottom;}
 [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint tid,ref GUI info);
 [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr hwnd,ref Point p);
 [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr hwnd,out RECT r);
 [StructLayout(LayoutKind.Sequential)] struct RECT{public int l,t,r,b;}
 [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr w,uint id,ref Guid iid,[MarshalAs(UnmanagedType.Interface)]out Accessibility.IAccessible obj);

 IntPtr owner; // the window being typed into
 int zoom=100;
 bool follow=true,phonetic=true,manual,quitting;
 volatile bool working;
 readonly SoundPlayer[] audio=new SoundPlayer[5];
 readonly System.Windows.Forms.Timer tracker=new System.Windows.Forms.Timer{Interval=90};
 readonly System.Windows.Forms.Timer holdTimer=new System.Windows.Forms.Timer{Interval=420};

 protected override bool ShowWithoutActivation{get{return true;}}
 protected override CreateParams CreateParams{get{var cp=base.CreateParams;cp.ExStyle|=0x08080088;return cp;}}
 protected override void WndProc(ref Message m){
  if(m.Msg==0x21){m.Result=new IntPtr(3);return;}
  if(m.Msg==0x312){KeyAction(m.WParam.ToInt32());return;}
  if((m.Msg==0x320||m.Msg==0x1A)&&tray!=null)ApplyAccent(); // Windows accent or light/dark setting changed
  base.WndProc(ref m);
 }

 // ---- Where the wheel sits
 static bool Valid(IntPtr w,Point p){RECT r;return GetWindowRect(w,out r)&&p.X>=r.l&&p.X<r.r&&p.Y>=r.t&&p.Y<r.b;}
 static Point? Caret(IntPtr w){
  GUI a=new GUI();a.cb=Marshal.SizeOf(a);if(!GetGUIThreadInfo(0,ref a)||GetForegroundWindow()!=w)return null;
  if(a.caret!=IntPtr.Zero&&a.bottom>a.top){var p=new Point(a.left,(a.bottom+a.top)/2);if(ClientToScreen(a.caret,ref p)&&Valid(w,p))return p;}
  Guid id=typeof(Accessibility.IAccessible).GUID;
  foreach(IntPtr handle in new[]{a.focus,w}){
   if(handle==IntPtr.Zero)continue;
   try{Accessibility.IAccessible acc;if(AccessibleObjectFromWindow(handle,0xfffffff8,ref id,out acc)==0&&acc!=null){
    int x,y,b,h;acc.accLocation(out x,out y,out b,out h,0);
    var p=new Point(x,y+h/2);if(h>0&&h<300&&Valid(w,p))return p;
   }}catch(COMException){}catch(InvalidCastException){}
  }
  try{
   var f=AutomationElement.FocusedElement;object obj;
   if(f==null||f.Current.IsPassword||!f.TryGetCurrentPattern(TextPattern.Pattern,out obj))return null;
   var sel=((TextPattern)obj).GetSelection();if(sel.Length==0)return null;
   var range=sel[0];var rects=range.GetBoundingRectangles();bool end=false;
   if(rects.Length==0){
    if(range.MoveEndpointByUnit(TextPatternRangeEndpoint.End,TextUnit.Character,1)==0){
     range.MoveEndpointByUnit(TextPatternRangeEndpoint.Start,TextUnit.Character,-1);end=true;}
    rects=range.GetBoundingRectangles();
   }
   if(rects.Length>0){var r=rects[0];var p=new Point((int)(end?r.Right:r.Left),(int)(r.Top+r.Height/2));if(r.Height>0&&Valid(w,p))return p;}
  }catch(Exception){}
  return null;
 }
 Point Center(){return new Point((int)goX+Pixels/2,(int)goY+Pixels/2);}
 void PlaceAt(Point p,bool instant){
  uint dx=96,dy;
  try{GetDpiForMonitor(MonitorFromPoint(p,2),0,out dx,out dy);}catch(DllNotFoundException){}catch(EntryPointNotFoundException){}
  S=dx/96f*zoom/100f;
  var a=Screen.FromPoint(p).WorkingArea;int n=Pixels;
  goX=Math.Max(a.Left,Math.Min(a.Right-n,p.X-n/2));
  goY=Math.Max(a.Top,Math.Min(a.Bottom-n,p.Y-n/2));
  if(instant){posX=goX;posY=goY;}
  Wake();
 }
 void Track(){
  if(!open)return;
  IntPtr front=GetForegroundWindow();if(front==IntPtr.Zero)return; // Windows reports none for an instant while focus settles
  if(!menu.Visible&&!held&&owner!=front){Dismiss();return;}
  // Never slide out from under a hand that is using the mouse.
  if(!follow||held||manual||working||menu.Visible||engaged)return;
  IntPtr w=owner;
  working=true;
  ThreadPool.QueueUserWorkItem(delegate{
   Point? p=null;try{p=Caret(w);}catch(Exception){}
   try{if(!quitting)BeginInvoke((Action)delegate{
    working=false;
    if(p.HasValue&&open&&follow&&!held&&!manual&&!menu.Visible&&!engaged&&w==GetForegroundWindow())PlaceAt(p.Value,false);
   });else working=false;}catch(InvalidOperationException){working=false;}
  });
 }
 void Open(){
  row=variant=0;punctuation=false;pending="";afterNN=false;
  owner=GetForegroundWindow();manual=engaged=keys=held=false;hot=pressed=-1;want=0;wheel=0;
  // Give the caret a moment to be found so the wheel opens in place rather than travelling there.
  Point at=Cursor.Position;
  if(follow){
   IntPtr w=owner;Point? found=null;var done=new ManualResetEvent(false);
   ThreadPool.QueueUserWorkItem(delegate{try{found=Caret(w);}catch(Exception){}done.Set();});
   if(done.WaitOne(120)&&found.HasValue)at=found.Value;
  }
  int fx;reduced=SystemParametersInfo(0x1042,0,out fx,0)&&fx==0;
  open=true;lastCursor=Cursor.Position;
  if(!Visible||seen==null)LookBehind(at); // still fading out: keep the clean copy from before
  PlaceAt(at,true);Refresh(false);sel=selTo;
  for(int h=0;h<20;h++){before[h]=null;turn[h]=1;}
  Render();Show();TopMost=true;
  BindKeys();tracker.Start();Wake();
 }
 void Dismiss(){
  if(!open)return;
  open=false;ReleaseKeys();tracker.Stop();holdTimer.Stop();held=dragging=false;hot=pressed=-1;Wake();
 }
 // The open keys: open in that script, swap to it, or close if already there.
 void Script(bool k){if(open&&kata==k)Dismiss();else SetScript(k);}
 void SetScript(bool k){
  kata=k;
  if(open){LeaveSymbols();ClearPending();Refresh(false);}else Open();
 }

 readonly bool preview;
 public KanaOrbit(bool test,bool preview){
  this.preview=preview;
  InitMap();FormBorderStyle=FormBorderStyle.None;AutoScaleMode=AutoScaleMode.None;StartPosition=FormStartPosition.Manual;
  ClientSize=new Size(320,320);ShowInTaskbar=false;Text="Kana Orbit";
  for(int i=0;i<5;i++){audio[i]=new SoundPlayer(Assembly.GetExecutingAssembly().GetManifestResourceStream(pitch[i]+".wav"));audio[i].Load();}
  persist=!test&&!preview;if(test)theme="dark";LoadSettings();LoadAccent();
  for(int h=0;h<20;h++){now[h]=CellAt(h);turn[h]=1;}
  if(test)return;
  BuildMenu();
  var create=Handle;
  if(!preview)ClaimCombos();
  tray=new NotifyIcon{Text="Kana Orbit",ContextMenuStrip=menu};
  ApplyAccent();tray.Visible=true;
  tray.MouseClick+=(s,e)=>{if(e.Button==MouseButtons.Left){if(open)Dismiss();else Open();}};
  if(!preview)ReportCombos();
  tracker.Tick+=(s,e)=>Track();
  holdTimer.Tick+=(s,e)=>{holdTimer.Stop();if(held&&CanHear(pressed)){Hear(pressed);Pulse(pressed);pressed=-1;}};
  Application.Idle+=OnIdle;
  FormClosed+=(s,e)=>{
   quitting=true;Application.Idle-=OnIdle;ReleaseKeys();ReleaseCombos();Hush();tracker.Stop();
   tray.Visible=false;tray.Dispose();FreeSurface();DropGlass();
  };
 }
 void Tell(string text){if(tray!=null)tray.ShowBalloonTip(4000,"Kana Orbit",text,ToolTipIcon.None);}

 // ---- Actions shared by keyboard and mouse
 int want;       // column to return to when moving between rows
 bool keys;      // the arrow-key cursor is showing
 bool engaged;   // the mouse is in use over the wheel
 bool CanUse(int h){return h>=10||h>=0&&CellAt(h).Enabled;}
 void ClearPending(){pending="";afterNN=false;Free(CancelId);}
 void LeaveSymbols(){if(punctuation&&keys)hot=7;punctuation=false;}
 void SetRow(int r){LeaveSymbols();ClearPending();row=(r%10+10)%10;variant=0;}
 void StepRow(int by){
  SetRow(row+by);
  if(keys){hot=want;for(int d=1;d<10&&!CanUse(hot);d++){
   int a=want+(d+1)/2*(d%2==1?1:-1),limit=want<5?5:10;if(a>=0&&a<limit&&CanUse(a))hot=a;
  }}
 }
 void Act(int h){
  if(!CanUse(h))return;
  if(h>=10){
   if(punctuation&&h-10==row)LeaveSymbols();
   else if(h-10==row&&pending.Length==0)variant=NextVariant;
   else SetRow(h-10);
  }else if(punctuation){Emit(FinishSymbol(symbols[h].ToString()));Pulse(h);}
  else if(h==7){ClearPending();punctuation=true;if(keys)hot=0;}
  else if(h==9){ClearPending();variant=NextVariant;if(keys&&!CanUse(hot))hot=want;}
  else{
   string text=CellAt(h).Text;bool partial=h<5&&pending.Length>0;string typed=partial?kana[pending+pitch[h]]:null;
   ClearPending();Emit(text);
   Pulse(partial?Reveal(typed):h);
  }
  Refresh(false);
 }
 // One step back: symbols, then unfinished romaji, then the last character typed.
 void Erase(){
  if(punctuation)LeaveSymbols();
  else if(pending.Length>0)ClearPending();
  else Send(new[]{new INPUT{type=1,key=8},new INPUT{type=1,key=8,flags=2}});
  Refresh(false);
 }
 string FinishSymbol(string mark){
  bool n=pending=="n";ClearPending();LeaveSymbols();
  return (n?Glyph("ん"):"")+mark;
 }
 void Emit(string text){
  var a=new INPUT[text.Length*2];
  for(int i=0;i<text.Length;i++){a[i*2]=new INPUT{type=1,scan=text[i],flags=4};a[i*2+1]=new INPUT{type=1,scan=text[i],flags=6};}
  Send(a);
 }
 void Send(INPUT[] a){
  if(a.Length==0||owner==IntPtr.Zero||owner==Handle||GetForegroundWindow()!=owner)return;
  if(SendInput((uint)a.Length,a,40)!=(uint)a.Length)Tell("That window is not accepting input.");
 }

 // ---- Mouse: scroll rows, click to type, right-click to erase, drag from a row to a letter
 bool held,dragging,rowJustSet;
 int wheel;Point grab,lastCursor;
 void UseMouse(){engaged=true;EndKeys();}
 protected override void OnMouseDown(MouseEventArgs e){
  int h=Hit(e.Location);if(h<0||!open)return;
  UseMouse();hot=h;
  if(e.Button==MouseButtons.Middle){SetScript(!kata);return;}
  if(e.Button==MouseButtons.Right){if(h<10)Erase();return;}
  if(e.Button!=MouseButtons.Left)return;
  held=true;grab=new Point(Cursor.Position.X-(int)posX,Cursor.Position.Y-(int)posY);
  if((ModifierKeys&Keys.Shift)!=0){dragging=manual=true;return;}
  pressed=h;rowJustSet=false;
  if(h>=10&&(h-10!=row||pending.Length>0)){rowJustSet=true;Act(h);} // rows respond on press so a drag can continue
  if(CanHear(h))holdTimer.Start();
  Wake();
 }
 protected override void OnMouseUp(MouseEventArgs e){
  int h=Hit(e.Location);
  if(e.Button==MouseButtons.Right&&h>=10&&open){ShowMenu();return;}
  if(e.Button!=MouseButtons.Left||!held)return;
  int from=pressed;
  held=dragging=false;holdTimer.Stop();pressed=-1;Wake();
  if(from<0||h<0)return;
  if(h==from?!rowJustSet:from>=10&&h<10)Act(h);
 }
 protected override void OnMouseMove(MouseEventArgs e){
  Point c=Cursor.Position;if(c==lastCursor||!open)return; // the wheel moved, not the hand
  lastCursor=c;
  if(dragging){posX=goX=c.X-grab.X;posY=goY=c.Y-grab.Y;Wake();return;}
  int h=Hit(e.Location);
  if(h>=0)UseMouse();
  if(h!=pressed)holdTimer.Stop();
  if(h==hot)return;
  hot=h;Cursor=h>=0?Cursors.Hand:Cursors.Default;Wake();
 }
 protected override void OnMouseLeave(EventArgs e){engaged=false;if(!keys&&hot>=0){hot=-1;Wake();}}
 protected override void OnMouseWheel(MouseEventArgs e){
  if(!open||held)return;
  UseMouse();wheel+=e.Delta;int n=wheel/120;wheel-=n*120;
  if(n==0)return;
  StepRow(-n);hot=Hit(PointToClient(Cursor.Position));Refresh(false);
 }

 // ---- Keyboard: keys are claimed only while the wheel is open; Enter and Delete only while the arrow cursor shows
 const int EscapeId=3,CancelId=4,BangId=5,AskId=6,LeftId=10,UpId=11,RightId=12,DownId=13,EnterId=14,DeleteId=15,LetterBase=100;
 const uint NoRepeat=0x4000,ShiftKey=4;
 readonly HashSet<int> activeKeys=new HashSet<int>();
 bool Bind(int id,int vk,uint mods){
  if(activeKeys.Contains(id))return true;
  if(!RegisterHotKey(Handle,id,mods,(uint)vk))return false;
  activeKeys.Add(id);return true;
 }
 void Free(int id){if(activeKeys.Remove(id))UnregisterHotKey(Handle,id);}
 void ReleaseKeys(){
  foreach(int id in activeKeys)UnregisterHotKey(Handle,id);
  activeKeys.Clear();punctuation=false;pending="";afterNN=false;
  if(keys){keys=false;hot=-1;}
 }
 void BindKeys(){
  ReleaseKeys();
  if(!open||menu.Visible)return;
  if(!Bind(EscapeId,27,NoRepeat)){Dismiss();Tell("Another program is using Esc, so the wheel cannot open.");return;}
  for(int i=0;i<4;i++)Bind(LeftId+i,0x25+i,0);
  Bind(BangId,0x31,NoRepeat|ShiftKey);Bind(AskId,0xBF,NoRepeat|ShiftKey);
  if(!phonetic)return;
  for(char c='A';c<='Z';c++){
   if(Bind(LetterBase+c,c,NoRepeat))continue;
   for(char d='A';d<c;d++)Free(LetterBase+d);
   Tell("Another program is using the "+c+" key. Romaji is off; the mouse and arrows still work.");return;
  }
  Bind(LetterBase+189,189,NoRepeat);Bind(LetterBase+222,222,NoRepeat);
 }
 void EndKeys(){
  if(!keys)return;
  keys=false;hot=-1;Free(EnterId);Free(DeleteId);Wake();
 }
 void Arrow(int id){
  bool first=!keys;
  if(first){
   keys=true;engaged=false;Bind(EnterId,13,NoRepeat);Bind(DeleteId,0x2E,0);
   if(hot<0||hot>=10||!CanUse(hot)){hot=CanUse(want)?want:0;}else first=false;
  }
  if(id==UpId||id==DownId){
   if(punctuation)LeaveSymbols();else StepRow(id==DownId?1:-1);
  }else{
   if(!first){int by=id==RightId?1:-1;do{hot=(hot+by+10)%10;}while(!CanUse(hot));}
   if(!punctuation)want=hot;
  }
  Refresh(false);
 }
 void KeyAction(int id){
  if(id==1||id==2){Script(id==2);return;}
  if(id==ReadId){ReadAloud();return;}
  if(!open||!activeKeys.Contains(id))return;
  if(owner!=GetForegroundWindow()){Dismiss();return;}
  if(id==EscapeId){if(punctuation){LeaveSymbols();Refresh(false);}else Dismiss();return;}
  if(id>=LeftId&&id<=DownId){Arrow(id);return;}
  if(id==EnterId){Act(hot);return;}
  if(id==DeleteId){Erase();return;}
  engaged=false;EndKeys();
  if(id==BangId||id==AskId){Emit(FinishSymbol(id==BangId?"！":"？"));Refresh(false);return;}
  punctuation=false;
  if(id==CancelId){ClearPending();Refresh(false);return;}
  int vk=id-LetterBase;string result;
  if(vk==189||vk==222){afterNN=false;result=(pending=="n"?"ん":"")+(vk==189?"ー":"");pending="";}
  else result=Parse((char)(vk+32));
  if(pending.Length>0)Bind(CancelId,8,NoRepeat);else Free(CancelId);
  if(result.Length>0){Emit(Glyph(result));Pulse(Reveal(result));}
  SelectPrefix();Refresh(false);
 }

 // Starting the program again replaces the running copy, so updating is just running the new file.
 delegate bool WindowCallback(IntPtr hwnd,IntPtr data);
 [DllImport("user32.dll")] static extern bool EnumWindows(WindowCallback cb,IntPtr state);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w,out uint id);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr w,System.Text.StringBuilder text,int count);
 [DllImport("user32.dll")] static extern bool PostMessage(IntPtr w,uint msg,IntPtr wp,IntPtr lp);
 static void ReplaceRunning(){
  var self=System.Diagnostics.Process.GetCurrentProcess();
  foreach(var other in System.Diagnostics.Process.GetProcessesByName("KanaOrbit")){
   using(other)try{
    if(other.Id==self.Id||other.SessionId!=self.SessionId)continue;
    EnumWindows(delegate(IntPtr h,IntPtr data){
     uint pid;GetWindowThreadProcessId(h,out pid);if(pid!=other.Id)return true;
     var caption=new System.Text.StringBuilder(128);GetWindowText(h,caption,128);
     if(caption.ToString()!="Kana Orbit")return true;
     PostMessage(h,0x10,IntPtr.Zero,IntPtr.Zero);return false;
    },IntPtr.Zero);
    other.WaitForExit(1500);
   }catch(Exception){}
  }
 }
 static bool Claim(Mutex gate){try{return gate.WaitOne(800);}catch(AbandonedMutexException){return true;}}

 static void Check(bool ok,string what){if(!ok)throw new Exception(what);}
 static void Test(string dir){
  using(var f=new KanaOrbit(true,false)){
   f.Verify();f.open=true;
   for(int i=0;i<10;i++){
    f.row=2;f.variant=1;f.Act(7);Check(f.punctuation&&f.CellAt(i).Text==symbols[i].ToString(),"symbol");
    f.Act(i);Check(!f.punctuation&&f.row==2&&f.variant==1,"symbol return");
   }
   f.pending="n";Check(f.FinishSymbol("！")=="ん！","n before symbol");
   for(int k=1;k<=2;k++){
    f.S=k;int c=f.Pixels/2;
    Check(f.Hit(new Point(c,c))==-1&&f.Hit(new Point(1,1))==-1,"open centre");
    for(int h=0;h<20;h++){var p=Mid(h);Check(f.Hit(new Point((int)(c+p.X*k),(int)(c+p.Y*k)))==h,"slot "+h);}
   }
   f.S=1;
   foreach(bool k in new[]{false,true}){
    f.kata=k;var set=new HashSet<string>();
    for(int r=0;r<10;r++){f.row=r;for(int v=0;v<4;v++)if(Index(r,v)>=0){f.variant=v;for(int h=0;h<20;h++){var cell=f.CellAt(h);if(v==0&&h<6&&cell.Enabled)set.Add(cell.Text);}}}
    Check(set.Count==46,"kana "+set.Count);
   }
   // Every row must be reachable from every column with the arrow keys, never landing on a blank.
   f.kata=false;f.keys=true;
   for(int w=0;w<10;w++){f.want=w;f.SetRow(0);for(int i=0;i<10;i++){f.StepRow(1);Check(f.CanUse(f.hot),"arrow row");if(w<5)Check(f.hot<5,"arrow column");}Check(f.row==0,"arrow wrap");}
   f.keys=false;f.hot=-1;f.SetRow(5);f.Act(15);Check(f.variant==1,"row again");f.Act(15);Check(f.variant==2,"row twice");f.Act(15);Check(f.variant==0,"row thrice");

   foreach(string ok in new[]{"Insert","Home","F9","Shift+F1","Ctrl+Space","Ctrl+`","Ctrl+Alt+H","Ctrl+Shift+=","Ctrl+Alt+Shift+Num5","PageDown"}){
    Combo c;Check(Combo.Parse(ok,out c)&&c.ToString()==ok,"shortcut "+ok);
   }
   foreach(string bad in new[]{"","A","5","Space","Shift+A","Ctrl+C","Alt+F4","Alt+H","Esc","Enter","Delete","Left","Ctrl+","nonsense"}){
    Combo c;Check(!Combo.Parse(bad,out c),"unsafe shortcut "+bad);
   }

   f.settingsPath=Path.Combine(dir,"settings-test.ini");f.persist=true;
   Combo.Parse("Ctrl+Alt+H",out f.combos[0]);Combo.Parse("F9",out f.combos[1]);f.theme="light";f.Save();f.theme="dark";
   f.combos[0]=defaults[0];f.combos[1]=defaults[1];f.LoadSettings();
   Check(f.combos[0].ToString()=="Ctrl+Alt+H"&&f.combos[1].ToString()=="F9","saved shortcuts");Check(f.theme=="light","saved theme");f.theme="dark";
   File.WriteAllLines(f.settingsPath,new[]{"hiragana=A","katakana=Insert"});
   f.combos[0]=defaults[0];f.combos[1]=defaults[1];f.LoadSettings();
   Check(f.combos[0].Same(defaults[0])&&f.combos[1].Same(defaults[1]),"bad shortcuts fall back");
   Check(IsJapanese("漢字")&&IsJapanese("aカ")&&!IsJapanese("hello, 1"),"japanese text");
   Check(Sounded("は")=="ハ"&&Sounded("きゃ")=="キャ","sounded kana");
   File.Delete(f.settingsPath);f.persist=false;

   Action<string,int> shot=(name,scale)=>{f.S=scale;f.Refresh(true);using(var b=f.Frame()){
    Check(b.GetPixel(f.Pixels/2,f.Pixels/2).A==0,"clear centre");b.Save(Path.Combine(dir,name));}f.S=1;};
   f.SetRow(0);shot("wheel.png",2);
   f.SetRow(2);f.hot=2;shot("wheel-focus.png",2);
   f.hot=9;f.row=1;shot("wheel-marks.png",2);
   f.hot=-1;f.row=0;f.pending="ky";f.SelectPrefix();shot("wheel-romaji.png",2);
   f.pending="";f.kata=true;f.SetRow(7);shot("wheel-katakana.png",2);
   f.kata=false;f.SetRow(2);f.punctuation=true;f.hot=1;shot("wheel-symbols.png",2);
   f.punctuation=false;f.hot=-1;f.SetRow(5);shot("wheel-100.png",1);
   f.mono=true;f.LoadAccent();f.SetRow(5);shot("wheel-grey.png",2);
   f.mono=false;f.theme="light";f.LoadAccent();f.SetRow(2);f.hot=2;shot("light-focus.png",2);
   f.hot=-1;f.row=0;f.pending="ky";f.SelectPrefix();shot("light-romaji.png",2);
   f.pending="";f.SetRow(2);f.punctuation=true;f.hot=1;shot("light-symbols.png",2);
   f.punctuation=false;f.hot=-1;f.mono=true;f.LoadAccent();f.SetRow(7);shot("light-grey.png",2);
  }
 }
 [STAThread] static void Main(string[] args){
  try{if(!SetProcessDpiAwarenessContext(new IntPtr(-4)))SetProcessDPIAware();}catch(EntryPointNotFoundException){SetProcessDPIAware();}
  Application.EnableVisualStyles();
  string mode=args.Length>0?args[0]:"",dir=args.Length>1?args[1]:".";
  if(mode=="/icon"){SaveIcon(dir);return;}
  if(mode=="/test"){
   try{Test(dir);File.WriteAllText(Path.Combine(dir,"check.txt"),"PASS");}
   catch(Exception ex){File.WriteAllText(Path.Combine(dir,"check.txt"),ex.ToString());Environment.ExitCode=1;}
   return;
  }
  // Development: runs beside an installed copy, without saved settings, and opens at once.
  // It claims no open keys unless two are given: /preview Ctrl+Alt+F9 Ctrl+Alt+F10, then optionally light or dark
  bool preview=mode=="/preview";
  if(preview){Run(true,args);return;}
  ReplaceRunning();
  using(var mutex=new Mutex(false,"Local\\MarkKanaOrbit_v2"))if(Claim(mutex))Run(false,args);
 }
 static void Run(bool preview,string[] args){
  using(var f=new KanaOrbit(false,preview)){
   f.FormClosed+=(s,e)=>Application.ExitThread();
   if(preview&&args.Length>2&&Combo.Parse(args[1],out f.combos[0])&&Combo.Parse(args[2],out f.combos[1]))f.ClaimCombos();
   if(preview&&args.Length>3){f.theme=args[3];f.ApplyAccent();}
   if(preview)f.BeginInvoke((Action)f.Open);
   Application.Run();
  }
 }
}
