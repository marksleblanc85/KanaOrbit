using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Windows.Forms;

// Tray icon, menu and saved settings.
partial class KanaOrbit {
 class FlatRenderer:ToolStripRenderer {
  Color Back,Line,Over,Text,Dim;
  public void Use(bool light){
   Func<int,Color> grey=v=>Color.FromArgb(v,v,v+2);
   Back=grey(light?250:28);Line=grey(light?222:54);Over=grey(light?234:52);Text=grey(light?26:240);Dim=grey(light?104:148);
  }
  static void Fill(Graphics g,Color c,Rectangle r){using(var b=new SolidBrush(c))g.FillRectangle(b,r);}
  protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e){Fill(e.Graphics,Back,e.AffectedBounds);}
  protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e){using(var p=new Pen(Line))e.Graphics.DrawRectangle(p,0,0,e.ToolStrip.Width-1,e.ToolStrip.Height-1);}
  protected override void OnRenderImageMargin(ToolStripRenderEventArgs e){}
  protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e){
   if(e.Item.Selected&&e.Item.Enabled)Fill(e.Graphics,Over,new Rectangle(4,0,e.Item.Width-7,e.Item.Height));
  }
  protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e){Fill(e.Graphics,Line,new Rectangle(12,e.Item.Height/2,e.Item.Width-23,1));}
  protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e){
   bool shortcut=e.Text!=e.Item.Text;
   e.TextColor=shortcut?Dim:Text;
   var r=new Rectangle(e.TextRectangle.X,0,e.TextRectangle.Width,e.Item.Height-1);
   TextRenderer.DrawText(e.Graphics,e.Text,e.TextFont,r,e.TextColor,e.TextFormat&~TextFormatFlags.Bottom|TextFormatFlags.VerticalCenter);
  }
  protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e){
   var g=e.Graphics;g.SmoothingMode=SmoothingMode.AntiAlias;
   float u=e.Item.Height/28f,x=e.ArrowRectangle.X+e.ArrowRectangle.Width/2f,y=(e.Item.Height-1)/2f;
   using(var p=new Pen(Dim,1.4f*u))g.DrawLines(p,new[]{new PointF(x-2*u,y-4*u),new PointF(x+2*u,y),new PointF(x-2*u,y+4*u)});
  }
  protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e){
   var g=e.Graphics;g.SmoothingMode=SmoothingMode.AntiAlias;
   var r=e.ImageRectangle;float u=r.Height/16f,x=r.X+r.Width/2f,y=(e.Item.Height-1)/2f+u;
   using(var p=new Pen(Text,1.6f*u){StartCap=LineCap.Round,EndCap=LineCap.Round,LineJoin=LineJoin.Round})
    g.DrawLines(p,new[]{new PointF(x-4*u,y),new PointF(x-1.2f*u,y+3*u),new PointF(x+4.2f*u,y-3.2f*u)});
  }
 }

 readonly FlatRenderer look=new FlatRenderer();
 NotifyIcon tray;ContextMenuStrip menu;IntPtr trayHandle;
 readonly List<Action> sync=new List<Action>();
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);

 ToolStripMenuItem Item(ToolStripItemCollection to,string text,string keys,Func<bool> on,Action run){
  var m=new ToolStripMenuItem(text){Padding=new Padding(0,4,0,4),ShortcutKeyDisplayString=keys};
  if(on!=null)sync.Add(()=>m.Checked=on());
  if(run!=null)m.Click+=(s,e)=>{run();Save();};
  to.Add(m);return m;
 }
 ToolStripItemCollection Sub(string text){
  var m=Item(menu.Items,text,null,null,null);m.DropDown.Renderer=menu.Renderer;m.DropDown.Font=menu.Font;m.DropDown.Padding=new Padding(1,5,1,5);
  return m.DropDownItems;
 }
 void BuildMenu(){
  menu=new ContextMenuStrip{Renderer=look,Font=new Font("Segoe UI",9.5f),ShowImageMargin=false,ShowCheckMargin=true,Padding=new Padding(1,5,1,5)};
  var top=menu.Items;
  var hira=Item(top,"Hiragana",null,()=>!kata,()=>SetScript(false));
  var kana=Item(top,"Katakana",null,()=>kata,()=>SetScript(true));
  top.Add(new ToolStripSeparator());
  Item(top,"Type in romaji",null,()=>phonetic,()=>phonetic=!phonetic);
  Item(top,"Follow the text cursor",null,()=>follow,()=>{follow=!follow;manual=false;});
  Item(top,"Show readings",null,()=>labels,()=>{labels=!labels;Refresh(false);});
  Item(top,"Frosted glass",null,()=>frosted,ToggleGlass);
  top.Add(new ToolStripSeparator());
  var t=Sub("Typeface");
  foreach(string f in faces){string name=f;if(Installed(name))Item(t,name,null,()=>face==name,()=>{SetFace(name);Redraw();});}
  t=Sub("Size");
  foreach(var o in new Dictionary<string,int>{{"Small",85},{"Medium",100},{"Large",125}}){int v=o.Value;Item(t,o.Key,null,()=>zoom==v,()=>{zoom=v;if(open)PlaceAt(Center(),true);Redraw();});}
  t=Sub("Opacity");
  foreach(var o in new Dictionary<string,int>{{"Light",178},{"Medium",226},{"Solid",246}}){int v=o.Value;Item(t,o.Key,null,()=>alpha==v,()=>{alpha=v;Redraw();});}
  t=Sub("Theme");
  foreach(var o in new Dictionary<string,string>{{"Match Windows","windows"},{"Light","light"},{"Dark","dark"}}){string v=o.Value;Item(t,o.Key,null,()=>theme==v,()=>{theme=v;ApplyAccent();});}
  t=Sub("Highlight");
  Item(t,"Windows accent",null,()=>!mono,()=>{mono=false;ApplyAccent();});
  Item(t,"Greyscale",null,()=>mono,()=>{mono=true;ApplyAccent();});
  if(Voices().Count>0){
   t=Sub("Voice");
   foreach(var v in Voices()){string name=v.Key;Item(t,name,null,()=>CurrentVoice()==name,()=>{voiceName=name;Say("こんにちは");});}
   t.Add(new ToolStripSeparator());
   Item(t,"Speak slowly",null,()=>slowly,()=>{slowly=!slowly;Say("こんにちは");});
  }
  t=Sub("Shortcuts");
  var openHira=Item(t,"Hiragana…",null,null,()=>BeginInvoke((Action)(()=>EditCombo(0))));
  var openKana=Item(t,"Katakana…",null,null,()=>BeginInvoke((Action)(()=>EditCombo(1))));
  var openRead=Item(t,"Read aloud…",null,null,()=>BeginInvoke((Action)(()=>EditCombo(2))));
  t.Add(new ToolStripSeparator());
  Item(t,"Use the original keys",null,()=>combos[0].Same(defaults[0])&&combos[1].Same(defaults[1])&&combos[2].Same(defaults[2]),ResetCombos);
  sync.Add(()=>{
   hira.ShortcutKeyDisplayString=openHira.ShortcutKeyDisplayString=combos[0].ToString();
   kana.ShortcutKeyDisplayString=openKana.ShortcutKeyDisplayString=combos[1].ToString();
   openRead.ShortcutKeyDisplayString=combos[2].ToString();
  });
  t=Sub("Controls");
  foreach(var pair in new[]{
   "Change row|Scroll  or  ↑ ↓","Choose a letter|← →","Type it|Click  or  Enter","Erase|Right-click  or  Delete","-",
   "Row, then letter|Drag across","Voiced and small forms|Click the row again","Swap scripts|Middle-click","Hear a letter|Hold it","Read highlighted text|See Shortcuts","Park the wheel|Shift-drag","-","Close|Esc"}){
   if(pair=="-"){t.Add(new ToolStripSeparator());continue;}
   var p=pair.Split('|');Item(t,p[0],p[1],null,null);
  }
  top.Add(new ToolStripSeparator());
  Item(top,"Quit",null,null,()=>Close());
  menu.Opening+=(s,e)=>{ReleaseKeys();foreach(var f in sync)f();if(open)Refresh(false);};
  menu.Closed+=(s,e)=>{if(!quitting&&open)BeginInvoke((Action)delegate{
   if(!open||quitting)return;
   if(Ours(GetForegroundWindow()))SetForegroundWindow(owner); // hand focus back to where the user was typing
   else owner=GetForegroundWindow();
   BindKeys();Refresh(false);
  });};
 }
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr w);
 static bool Ours(IntPtr w){uint id;GetWindowThreadProcessId(w,out id);using(var self=System.Diagnostics.Process.GetCurrentProcess())return id==self.Id;}
 // The menu needs focus while it is up, or Esc and clicking elsewhere would not close it.
 void ShowMenu(){SetForegroundWindow(Handle);menu.Show(Cursor.Position);}
 void Redraw(){if(open)Wake();}
 void ApplyAccent(){
  LoadAccent();ToneGlass();look.Use(light);Redraw();
  if(tray==null)return;
  int n=SystemInformation.SmallIconSize.Width;
  using(var b=Mark(n,accent)){
   IntPtr h=b.GetHicon();tray.Icon=Icon.FromHandle(h);
   if(trayHandle!=IntPtr.Zero)DestroyIcon(trayHandle);trayHandle=h;
  }
 }

 // Settings live beside the program so it stays portable. If the folder is read-only they last for the session.
 bool persist;
 string settingsPath=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"KanaOrbit.ini");
 void LoadSettings(){
  string typeface=null;Combo c;
  try{
   if(persist&&File.Exists(settingsPath))foreach(string line in File.ReadAllLines(settingsPath)){
    int at=line.IndexOf('=');if(at<0)continue;
    string k=line.Substring(0,at).Trim(),v=line.Substring(at+1).Trim();int n;bool isInt=int.TryParse(v,out n);
    switch(k){
     case "typeface":typeface=v;break;
     case "size":if(isInt)zoom=Math.Max(70,Math.Min(200,n));break;
     case "opacity":if(isInt)alpha=Math.Max(120,Math.Min(255,n));break;
     case "theme":if(v=="light"||v=="dark"||v=="windows")theme=v;break;
     case "frosted":frosted=v!="0";break;
     case "greyscale":mono=v=="1";break;
     case "readings":labels=v!="0";break;
     case "romaji":phonetic=v!="0";break;
     case "follow":follow=v!="0";break;
     case "hiragana":if(Combo.Parse(v,out c))combos[0]=c;break;
     case "readaloud":if(Combo.Parse(v,out c))combos[2]=c;break;
     case "voice":voiceName=v==""?null:v;break;
     case "slowly":slowly=v=="1";break;
     case "katakana":if(Combo.Parse(v,out c))combos[1]=c;break;
    }
   }
  }catch(IOException){}catch(UnauthorizedAccessException){}
  if(combos[0].Same(combos[1])||combos[0].Same(combos[2])||combos[1].Same(combos[2]))for(int i=0;i<3;i++)combos[i]=defaults[i];
  SetFace(typeface);labelsOn=labels?1:0;
 }
 void Save(){
  if(!persist)return;
  try{File.WriteAllLines(settingsPath,new[]{"typeface="+face,"size="+zoom,"opacity="+alpha,"theme="+theme,"frosted="+(frosted?1:0),"greyscale="+(mono?1:0),"readings="+(labels?1:0),"romaji="+(phonetic?1:0),"follow="+(follow?1:0),"hiragana="+combos[0],"katakana="+combos[1],"readaloud="+combos[2],"voice="+voiceName,"slowly="+(slowly?1:0)});}
  catch(IOException){}catch(UnauthorizedAccessException){}
 }
}
