using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

// The two keys that open the wheel, and the window for changing them.
partial class KanaOrbit {
 struct Combo {
  public int Key;public uint Mods; // Mods as RegisterHotKey expects: 1 Alt, 2 Ctrl, 4 Shift
  public Combo(int key,uint mods){Key=key;Mods=mods;}
  public bool Same(Combo o){return Key==o.Key&&Mods==o.Mods;}
  public override string ToString(){return ModText(Mods)+KeyName(Key);}

  public static string ModText(uint m){return ((m&2)!=0?"Ctrl+":"")+((m&1)!=0?"Alt+":"")+((m&4)!=0?"Shift+":"");}
  // Only keys that can be used have a name. Editing, arrow and Esc keys belong to the wheel or to typing.
  static string KeyName(int k){
   if(k>=0x70&&k<=0x87)return "F"+(k-0x6F);
   if(k>='A'&&k<='Z'||k>='0'&&k<='9')return ((char)k).ToString();
   if(k>=0x60&&k<=0x69)return "Num"+(k-0x60);
   switch(k){
    case 0x2D:return "Insert";case 0x24:return "Home";case 0x23:return "End";
    case 0x21:return "PageUp";case 0x22:return "PageDown";case 0x13:return "Pause";case 0x91:return "ScrollLock";
    case 0x20:return "Space";case 0xC0:return "`";case 0xBA:return ";";case 0xBB:return "=";case 0xBC:return ",";
    case 0xBD:return "-";case 0xBE:return ".";case 0xBF:return "/";case 0xDB:return "[";case 0xDC:return "\\";case 0xDD:return "]";case 0xDE:return "'";
   }
   return null;
  }
  // Function and navigation keys work alone. Anything that types a character needs two modifiers,
  // so everyday shortcuts such as Ctrl+C are never taken over. Ctrl+Space and Ctrl+` are free to use.
  public bool Usable{get{
   if(KeyName(Key)==null||Key==0x73&&Mods==1)return false; // Alt+F4 closes windows
   bool special=Key>=0x70&&Key<=0x87||Key==0x2D||Key>=0x21&&Key<=0x24||Key==0x13||Key==0x91;
   bool two=Mods==3||Mods==5||Mods==6||Mods==7;
   return special||two||Mods==2&&(Key==0x20||Key==0xC0);
  }}
  public static bool Parse(string s,out Combo c){
   c=new Combo();s=s.Replace(" ","");
   foreach(var m in new[]{"Ctrl+","Alt+","Shift+"}){
    int at=s.IndexOf(m,StringComparison.OrdinalIgnoreCase);if(at<0)continue;
    s=s.Remove(at,m.Length);c.Mods|=m=="Ctrl+"?2u:m=="Alt+"?1u:4u;
   }
   for(int k=1;k<255;k++)if(string.Equals(KeyName(k),s,StringComparison.OrdinalIgnoreCase)){c.Key=k;return c.Usable;}
   return false;
  }
 }

 static readonly Combo[] defaults={new Combo(0x2D,0),new Combo(0x24,0)};
 static readonly string[] scripts={"Hiragana","Katakana"};
 readonly Combo[] combos={defaults[0],defaults[1]}; // hiragana, katakana; hotkey ids 1 and 2
 readonly bool[] claimed=new bool[2];

 void ClaimCombos(){for(int i=0;i<2;i++)if(!claimed[i])claimed[i]=RegisterHotKey(Handle,i+1,NoRepeat|combos[i].Mods,(uint)combos[i].Key);}
 void ReleaseCombos(){for(int i=0;i<2;i++)if(claimed[i]){UnregisterHotKey(Handle,i+1);claimed[i]=false;}}
 void ReportCombos(){
  if(claimed[0]&&claimed[1])return;
  bool both=!claimed[0]&&!claimed[1];
  Tell("Another program is using "+(both?combos[0]+" and "+combos[1]:combos[claimed[0]?1:0].ToString())+". Right-click this icon and open Shortcuts to choose "+(both?"other keys.":"another key."));
 }
 // Returns what went wrong, or null once the new key is working. The old keys are released while this runs.
 string TryCombo(int which,Combo c){
  if(!c.Usable)return "Use a function key, or add Ctrl+Alt";
  Combo mine=combos[which],other=combos[1-which];
  if(!c.Same(other)){
   if(!RegisterHotKey(Handle,which+1,NoRepeat|c.Mods,(uint)c.Key))return c+" is used by another program";
   UnregisterHotKey(Handle,which+1);
  }else combos[1-which]=mine; // choosing the other script's key swaps the two
  combos[which]=c;return null;
 }
 void EditCombo(int which){
  Dismiss();ReleaseCombos();
  using(var w=new KeyWindow(this,which))w.ShowDialog();
  ClaimCombos();ReportCombos();Save();
 }
 void ResetCombos(){ReleaseCombos();for(int i=0;i<2;i++)combos[i]=defaults[i];ClaimCombos();ReportCombos();}

 class KeyWindow:Form {
  readonly KanaOrbit app;readonly int which;readonly float u;
  string shown,note="Press a new key";bool done,problem;
  readonly Timer close=new Timer{Interval=650};
  public KeyWindow(KanaOrbit owner,int script){
   app=owner;which=script;shown=app.combos[which].ToString();
   var screen=Screen.FromPoint(Cursor.Position).WorkingArea;uint x=96,y;
   try{GetDpiForMonitor(MonitorFromPoint(Cursor.Position,2),0,out x,out y);}catch(DllNotFoundException){}catch(EntryPointNotFoundException){}
   u=x/96f;
   Text="Kana Orbit shortcut";AutoScaleMode=AutoScaleMode.None;FormBorderStyle=FormBorderStyle.None;StartPosition=FormStartPosition.Manual;
   DoubleBuffered=true;ShowInTaskbar=false;TopMost=true;KeyPreview=true;BackColor=app.Surface;
   Size=new Size((int)(340*u),(int)(196*u));
   Location=new Point(screen.X+(screen.Width-Width)/2,screen.Y+(screen.Height-Height)/2);
   close.Tick+=(s,e)=>{close.Stop();Close();};
   Shown+=(s,e)=>{SetForegroundWindow(Handle);Activate();};
   Deactivate+=(s,e)=>{if(!done)Close();};
  }
  static uint Held(){var m=ModifierKeys;return ((m&Keys.Control)!=0?2u:0)|((m&Keys.Alt)!=0?1u:0)|((m&Keys.Shift)!=0?4u:0);}
  protected override bool ProcessCmdKey(ref Message msg,Keys data){
   if(done)return true;
   int k=(int)(data&Keys.KeyCode);uint mods=Held();
   if(k==27){Close();return true;}
   if(k==16||k==17||k==18){Waiting();return true;}
   var c=new Combo(k,mods);string error=app.TryCombo(which,c);
   problem=error!=null;
   if(problem)note=error;
   else{shown=c.ToString();note="Saved";done=true;close.Start();}
   Invalidate();return true;
  }
  void Waiting(){
   uint m=Held();problem=false;note="Press a new key";
   shown=m==0?app.combos[which].ToString():Combo.ModText(m)+"…";Invalidate();
  }
  protected override void OnKeyUp(KeyEventArgs e){if(!done&&!problem)Waiting();e.Handled=true;}
  protected override void OnMouseDown(MouseEventArgs e){if(!done)Close();}
  protected override void Dispose(bool d){if(d)close.Dispose();base.Dispose(d);}
  void Line(Graphics g,string t,float y,float size,Color c,bool strong){
   using(var f=new Font(strong?"Segoe UI Semibold":"Segoe UI",size*u,GraphicsUnit.Pixel))
    TextRenderer.DrawText(g,t,f,new Rectangle(0,(int)((y-20)*u),Width,(int)(40*u)),c,BackColor,TextFormatFlags.HorizontalCenter|TextFormatFlags.VerticalCenter|TextFormatFlags.NoPrefix);
  }
  protected override void OnPaint(PaintEventArgs e){
   var g=e.Graphics;g.SmoothingMode=SmoothingMode.AntiAlias;
   Line(g,scripts[which]+" shortcut",30,14,Mix(app.Surface,app.Ink,.78),false);
   string label=shown.Replace("+"," + ");
   using(var f=new Font("Segoe UI Semibold",22*u,GraphicsUnit.Pixel)){
    var flags=TextFormatFlags.HorizontalCenter|TextFormatFlags.VerticalCenter|TextFormatFlags.NoPrefix|TextFormatFlags.SingleLine;
    int w=Math.Max((int)(96*u),TextRenderer.MeasureText(g,label,f,Size.Empty,flags).Width+(int)(28*u)),h=(int)(52*u);
    var r=new Rectangle((Width-w)/2,(int)(58*u),w,h);
    Color fill=done?app.accent:app.light?app.TileLow:app.Tile;float d=14*u;
    using(var p=new GraphicsPath())using(var b=new SolidBrush(fill)){
     p.AddArc(r.X,r.Y,d,d,180,90);p.AddArc(r.Right-d,r.Y,d,d,270,90);p.AddArc(r.Right-d,r.Bottom-d,d,d,0,90);p.AddArc(r.X,r.Bottom-d,d,d,90,90);p.CloseFigure();
     g.FillPath(b,p);
    }
    TextRenderer.DrawText(g,label,f,r,done?app.onAccent:app.Ink,fill,flags);
   }
   Line(g,note,136,14,problem||done?app.Ink:Mix(app.Surface,app.Ink,.78),problem);
   if(!done)Line(g,"Esc to cancel",164,12,Mix(app.Surface,app.Ink,.62),false);
   using(var pen=new Pen(Mix(app.Surface,app.Ink,.18)))g.DrawRectangle(pen,0,0,Width-1,Height-1);
  }
 }
}
