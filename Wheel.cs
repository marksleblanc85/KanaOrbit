using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

// Geometry, drawing and motion. All layout is in logical units (R = 160) and scaled on output.
partial class KanaOrbit {
 // Two bands of ten segments, all exactly Gap apart. Highlights fill a segment edge to edge.
 const float R=160,Rim=158,Hole=48,Seam=100,Gap=4,Corner=7;
 const float InnerMid=74,OuterMid=129;

 float S=1; // physical pixels per logical unit
 int Pixels{get{return (int)Math.Ceiling(2*R*S);}}

 static PointF Polar(double deg,double rad){double a=deg*Math.PI/180;return new PointF((float)(rad*Math.Sin(a)),(float)(-rad*Math.Cos(a)));}
 static PointF Mid(int h){return Polar((h%10-2)*36,h>=10?InnerMid:OuterMid);}

 // A ring segment with parallel sides and soft corners, centred on a slot (fractions glide between slots).
 static GraphicsPath Wedge(double slot,bool inner){
  double r=inner?Hole:Seam+Gap/2,t=inner?Seam-Gap/2:Rim,k=.45,c=Corner;
  double a=(slot-2)*36-18,b=a+36;
  Func<double,double> inset=rad=>Math.Asin(Gap/2/rad)*180/Math.PI;
  Func<double,double> arc=rad=>c/rad*180/Math.PI;
  double ai=a+inset(r),bi=b-inset(r),ao=a+inset(t),bo=b-inset(t),u=arc(r),v=arc(t);
  var p=new GraphicsPath();
  p.AddArc((float)-t,(float)-t,(float)(2*t),(float)(2*t),(float)(ao+v-90),(float)(bo-ao-2*v));
  p.AddBezier(Polar(bo-v,t),Polar(bo-v*k,t),Polar(b-inset(t-c*k),t-c*k),Polar(b-inset(t-c),t-c));
  p.AddLine(Polar(b-inset(t-c),t-c),Polar(b-inset(r+c),r+c));
  p.AddBezier(Polar(b-inset(r+c),r+c),Polar(b-inset(r+c*k),r+c*k),Polar(bi-u*k,r),Polar(bi-u,r));
  p.AddArc((float)-r,(float)-r,(float)(2*r),(float)(2*r),(float)(bi-u-90),(float)(ai-bi+2*u));
  p.AddBezier(Polar(ai+u,r),Polar(ai+u*k,r),Polar(a+inset(r+c*k),r+c*k),Polar(a+inset(r+c),r+c));
  p.AddLine(Polar(a+inset(r+c),r+c),Polar(a+inset(t-c),t-c));
  p.AddBezier(Polar(a+inset(t-c),t-c),Polar(a+inset(t-c*k),t-c*k),Polar(ao+v*k,t),Polar(ao+v,t));
  p.CloseFigure();return p;
 }
 // Slot under a client point: 0-9 outer, 10-19 inner, -1 for the open centre and outside.
 int Hit(Point p){
  double x=p.X-Pixels/2.0,y=p.Y-Pixels/2.0,r=Math.Sqrt(x*x+y*y)/S;
  if(r<Hole||r>Rim)return -1;
  int i=((int)Math.Floor(Math.Atan2(x,-y)*5/Math.PI+12.5))%10;
  return r<Seam?i+10:i;
 }

 // ---- Type. Glyphs are outlines, centred on their ink, so they scale and move without hinting jitter.
 string face="Noto Sans JP";
 static readonly string[] faces={"Noto Sans JP","Noto Sans JP Black","BIZ UDPGothic","Yu Gothic UI","Meiryo"};
 readonly Dictionary<string,GraphicsPath> outlines=new Dictionary<string,GraphicsPath>();
 static bool Installed(string name){try{using(new FontFamily(name))return true;}catch(ArgumentException){return false;}}
 void SetFace(string name){
  face=null;
  if(name!=null&&Installed(name))face=name;
  else foreach(string f in faces)if(face==null&&Installed(f))face=f;
  if(face==null)face="Microsoft Sans Serif";
  foreach(var p in outlines.Values)p.Dispose();
  outlines.Clear();
 }
 GraphicsPath Outline(string text,bool label){
  string key=(label?"l":"g")+text;GraphicsPath path;
  if(outlines.TryGetValue(key,out path))return path;
  path=new GraphicsPath(FillMode.Winding); // strokes overlap in variable fonts
  using(var family=new FontFamily(label?(Installed("Segoe UI Semibold")?"Segoe UI Semibold":"Segoe UI"):face)){
   var style=!label&&!face.EndsWith("Black")&&family.IsStyleAvailable(FontStyle.Bold)?FontStyle.Bold:FontStyle.Regular;
   path.AddString(text,family,(int)style,100,PointF.Empty,StringFormat.GenericTypographic);
   var b=path.GetBounds();float dy=-(b.Top+b.Height/2);
   if(label){ // labels share a baseline instead
    float baseline=family.GetCellAscent(style)*100f/family.GetEmHeight(style);
    dy=-baseline+(char.IsUpper(text[0])?35:26);
   }
   using(var m=new Matrix(1,0,0,1,-(b.Left+b.Width/2),dy))path.Transform(m);
  }
  return outlines[key]=path;
 }
 void Type(Graphics g,string text,bool label,float x,float y,float size,Color c,double opacity){
  if(text.Length==0||opacity<.01)return;
  var state=g.Save();
  g.TranslateTransform(x,y);g.ScaleTransform(size/100,size/100);
  using(var brush=new SolidBrush(Fade(c,opacity)))g.FillPath(brush,Outline(text,label));
  g.Restore(state);
 }
 static Color Fade(Color c,double a){return Color.FromArgb((int)Math.Round(255*Math.Max(0,Math.Min(1,a))),c);}
 static Color Mix(Color a,Color b,double t){t=Math.Max(0,Math.Min(1,t));return Color.FromArgb((int)(a.R+(b.R-a.R)*t),(int)(a.G+(b.G-a.G)*t),(int)(a.B+(b.B-a.B)*t));}

 // ---- Colour: greys for the light or dark theme, and one accent for the selection.
 // Gutter tints the gaps, Tile holds kana, TileLow holds rows and tools, Touch lays over a tile on hover.
 string theme="windows"; // windows, light or dark
 bool light,mono;
 Color Gutter,Tile,TileLow,Ink,Touch,Surface;
 void LoadTheme(){
  light=theme=="light";
  if(theme=="windows"){
   object v=null;
   try{v=Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize","AppsUseLightTheme",null);}catch(Exception){}
   light=v is int&&(int)v==1;
  }
  object see=null;
  try{see=Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize","EnableTransparency",null);}catch(Exception){}
  clear=!(see is int&&(int)see==0);
  Func<int,int,int,Color> c=Color.FromArgb;
  Gutter=light?c(100,100,106):c(24,24,26);
  Tile=light?c(253,253,254):c(64,64,68);
  TileLow=light?c(234,234,237):c(47,47,51);
  Ink=light?c(26,26,28):c(250,250,250);
  Touch=light?Color.Black:Color.White;
  Surface=light?c(249,249,250):c(24,24,26);
 }
 Color accent=Color.White,onAccent=Color.Black;
 static double Luma(Color c){
  Func<int,double> f=v=>{double x=v/255.0;return x<=.03928?x/12.92:Math.Pow((x+.055)/1.055,2.4);};
  return .2126*f(c.R)+.7152*f(c.G)+.0722*f(c.B);
 }
 static double Contrast(Color a,Color b){double x=Luma(a),y=Luma(b);return (Math.Max(x,y)+.05)/(Math.Min(x,y)+.05);}
 void LoadAccent(){
  LoadTheme();
  accent=light?Color.FromArgb(44,44,48):Color.FromArgb(240,240,240);
  if(!mono){
   object v=null;
   try{v=Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\DWM","AccentColor",null);}catch(Exception){}
   if(v is int){int n=(int)v;accent=Color.FromArgb(n&255,(n>>8)&255,(n>>16)&255);}
   else accent=Color.FromArgb(255,SystemColors.Highlight);
   for(int i=0;i<12&&Contrast(accent,light?TileLow:Surface)<3;i++)accent=Mix(accent,Touch,.1); // keep any accent visible on the tiles
  }
  onAccent=Contrast(Color.White,accent)>=3.6?Color.White:Color.FromArgb(18,18,20);
 }

 // ---- Motion. Everything eases toward a target, so any change can interrupt any other.
 bool open,labels=true,reduced;
 int alpha=226,hot=-1,pressed=-1;
 float shown,sel,selTo,labelsOn=1,modeOn;
 readonly float[] heat=new float[20],push=new float[20],pulse=new float[20],turn=new float[20];
 readonly Cell[] now=new Cell[20],before=new Cell[20];
 float posX,posY,goX,goY;
 bool animating;
 readonly Stopwatch clock=Stopwatch.StartNew();
 double last;

 static bool Ease(ref float v,float to,double dt,double tau){
  if(v==to)return false;
  v+=(to-v)*(float)(1-Math.Exp(-dt/tau));
  if(Math.Abs(to-v)<.004f)v=to;
  return true;
 }
 // Call after any state change: works out what is different and animates only that.
 void Refresh(bool instant){
  float d=row-(selTo%10+10)%10;
  if(d>5)d-=10;if(d<-5)d+=10;
  selTo+=d;
  for(int h=0;h<20;h++){
   var c=CellAt(h);if(c.Same(now[h]))continue;
   before[h]=now[h];now[h]=c;turn[h]=h<5?-.12f*h:0; // letters arrive a beat apart
  }
  if(instant)Step(99);else Wake();
 }
 void Pulse(int h){if(h>=0){pulse[h]=1;Wake();}}
 bool Step(double dt){
  if(reduced)dt=99;
  bool busy=Ease(ref shown,open?1:0,dt,open?.045:.03);
  busy|=Ease(ref sel,selTo,dt,.05);
  if(sel==selTo&&Math.Abs(sel)>=10)sel=selTo=(sel%10+10)%10;
  busy|=Ease(ref labelsOn,labels?1:0,dt,.05);
  busy|=Ease(ref modeOn,punctuation?1:0,dt,.05);
  for(int h=0;h<20;h++){
   busy|=Ease(ref heat[h],h==hot?1:0,dt,h==hot?.025:.08);
   busy|=Ease(ref push[h],h==pressed?1:0,dt,h==pressed?.02:.07);
   busy|=Ease(ref pulse[h],0,dt,.14);
   if(turn[h]<1){turn[h]=Math.Min(1,turn[h]+(float)(dt/.15));busy=true;}
  }
  if(posX!=goX||posY!=goY){
   busy=true;
   Ease(ref posX,goX,dt,.055);Ease(ref posY,goY,dt,.055);
   if(Math.Abs(goX-posX)<.5&&Math.Abs(goY-posY)<.5){posX=goX;posY=goY;}
  }
  return busy;
 }

 [StructLayout(LayoutKind.Sequential)] struct MSG{public IntPtr h;public uint m;public IntPtr w,l;public uint t;public int x,y;}
 [DllImport("user32.dll")] static extern bool PeekMessage(out MSG m,IntPtr h,uint a,uint b,uint remove);
 [DllImport("dwmapi.dll")] static extern int DwmFlush();
 void Wake(){
  if(!animating){animating=true;last=clock.Elapsed.TotalSeconds-.008;}
 }
 // Runs once per display refresh while something is moving, and not at all otherwise.
 void OnIdle(object s,EventArgs e){
  MSG m;
  while(animating&&!quitting&&!PeekMessage(out m,IntPtr.Zero,0,0,0)){
   double t=clock.Elapsed.TotalSeconds,dt=Math.Min(.05,t-last);last=t;
   bool busy=Step(dt);
   Render();
   if(!open&&shown==0){Hide();DropGlass();Array.Clear(pulse,0,20);Array.Clear(heat,0,20);busy=false;}
   if(!busy)animating=false;
   else if(DwmFlush()!=0)Thread.Sleep(8);
  }
 }

 // ---- Drawing
 static float Smooth(float t){t=Math.Max(0,Math.Min(1,t));return 1-(1-t)*(1-t)*(1-t);}
 void Draw(Graphics g){
  g.Clear(Color.Transparent);
  g.SmoothingMode=SmoothingMode.AntiAlias;g.PixelOffsetMode=PixelOffsetMode.HighQuality;
  float grow=S*(.94f+.06f*shown);
  g.TranslateTransform(Pixels/2f,Pixels/2f);g.ScaleTransform(grow,grow);

  // A faint backing tints the seams, so the pointer never falls through between two segments.
  double full=alpha/255.0,seam=full*.3,tile=1-(1-full)/(1-seam);
  bool glass=Glassy;if(glass){tile=Math.Pow(full,3)*.62;AimGlass(grow);}
  using(var disc=new GraphicsPath())using(var b=new SolidBrush(Fade(Gutter,seam))){
   float o=Rim,n=Hole;
   disc.AddEllipse(-o,-o,2*o,2*o);disc.AddEllipse(-n,-n,2*n,2*n);g.FillPath(b,disc);
  }
  for(int h=0;h<20;h++){
   Cell a=before[h]??now[h],b=now[h];float t=Smooth(turn[h]);
   double live=(a.Enabled?1-t:0)+(b.Enabled?t:0),bright=h>=10?0:(a.Quiet?0:1-t)+(b.Quiet?0:t);
   using(var p=Wedge(h%10,h>=10))using(var fill=new SolidBrush(Fade(Mix(TileLow,Tile,bright),tile*(.45+.55*live)))){if(glass)g.FillPath(frostBrush,p);g.FillPath(fill,p);if(glass)using(var edge=new Pen(Fade(Color.White,(light?.5:.12)*live),1)){g.SetClip(p);g.DrawPath(edge,p);g.ResetClip();}}
  }
  for(int h=0;h<20;h++){
   float lift=.13f*heat[h]*(now[h].Enabled||h>=10?1:0)+.07f*push[h];
   if(lift<.004&&pulse[h]<.01)continue;
   using(var p=Wedge(h%10,h>=10)){
    if(lift>=.004)using(var b=new SolidBrush(Fade(Touch,lift)))g.FillPath(b,p);
    if(pulse[h]>=.01)using(var b=new SolidBrush(Fade(accent,pulse[h])))g.FillPath(b,p);
   }
  }
  using(var p=Wedge(sel,true))using(var b=new SolidBrush(accent))g.FillPath(b,p);

  for(int h=0;h<20;h++){
   float t=turn[h],old=1-Smooth(t*1.6f),fresh=Smooth(t);
   if(before[h]!=null&&old>.01)DrawCell(g,h,before[h],old,0);
   DrawCell(g,h,now[h],before[h]==null?1:fresh,before[h]==null?0:1-fresh);
  }
 }
 void DrawCell(Graphics g,int h,Cell c,float opacity,float away){
  bool inner=h>=10;
  float d=0;
  if(inner){d=Math.Abs(((sel-(h-10))%10+10)%10);d=Math.Max(0,1-Math.Min(d,10-d));}
  float lit=inner?d:pulse[h];
  double strength=!c.Enabled?.16:inner?.74+.26*Math.Max(lit,heat[h]):c.Quiet?.66+.34*heat[h]:1;
  if(inner)strength*=1-.55*modeOn*(1-Math.Max(lit,heat[h]));
  Color ink=Mix(Ink,onAccent,lit);

  // A hint appears only when you reach for it; the glyph makes room as it does.
  float tag=c.Label==""||!c.Enabled?0:c.HintOnly?Math.Max(heat[h],0):labelsOn;
  PointF q=Mid(h),slide=Polar((h%10-2)*36,-5*away);
  float x=q.X+slide.X,y=q.Y+slide.Y;
  float size=(inner?20:29)*c.Size*(1+.05f*heat[h]+.10f*pulse[h]-.07f*push[h]);
  Type(g,c.Text,false,x,y-(inner?5.5f:7)*tag,size,ink,strength*opacity);
  Type(g,c.Label,true,x,y+(inner?12:16),inner?10:12,ink,tag*opacity*(lit>.5?.9:inner?.82*strength:.7));
 }

 // ---- Layered window surface, kept between frames
 Bitmap surface;IntPtr surfaceDC,surfaceBits,surfaceOld;Graphics surfaceG;
 [StructLayout(LayoutKind.Sequential)] struct BMI{public int size,w,h;public short planes,bits;public int comp,img,xp,yp,used,imp,pad;}
 [DllImport("gdi32.dll")] static extern IntPtr CreateDIBSection(IntPtr dc,ref BMI info,uint use,out IntPtr bits,IntPtr sec,uint off);
 [StructLayout(LayoutKind.Sequential,Pack=1)] struct Blend{public byte op,flags,opacity,format;}
 [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr hwnd,IntPtr dc,ref Point loc,ref Size size,IntPtr src,ref Point origin,int key,ref Blend b,int flags);
 [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
 [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc,IntPtr obj);
 [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr obj);
 [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
 void FreeSurface(){
  if(surface==null)return;
  surfaceG.Dispose();surface.Dispose();surface=null;
  SelectObject(surfaceDC,surfaceOld);DeleteObject(surfaceBits);DeleteDC(surfaceDC);
 }
 void Render(){
  if(!IsHandleCreated||IsDisposed)return;
  int n=Pixels;
  if(surface==null||surface.Width!=n){
   FreeSurface();
   var info=new BMI{size=40,w=n,h=-n,planes=1,bits=32};IntPtr bits;
   surfaceDC=CreateCompatibleDC(IntPtr.Zero);
   surfaceBits=CreateDIBSection(surfaceDC,ref info,0,out bits,IntPtr.Zero,0);
   surfaceOld=SelectObject(surfaceDC,surfaceBits);
   surface=new Bitmap(n,n,n*4,System.Drawing.Imaging.PixelFormat.Format32bppPArgb,bits);
   surfaceG=Graphics.FromImage(surface);
  }
  surfaceG.ResetTransform();Draw(surfaceG);surfaceG.Flush(FlushIntention.Sync);
  Point at=new Point((int)Math.Round(posX),(int)Math.Round(posY)),origin=Point.Empty;Size size=new Size(n,n);
  var blend=new Blend{opacity=(byte)Math.Round(255*shown),format=1};
  UpdateLayeredWindow(Handle,IntPtr.Zero,ref at,ref size,surfaceDC,ref origin,0,ref blend,2);
 }
 Bitmap Frame(){
  var b=new Bitmap(Pixels,Pixels,System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
  using(var g=Graphics.FromImage(b))Draw(g);
  return b;
 }

 // ---- App mark: the wheel itself, reduced to a ring and one lit segment.
 static Bitmap Mark(int n,Color lit){
  var b=new Bitmap(n,n,System.Drawing.Imaging.PixelFormat.Format32bppArgb);
  using(var g=Graphics.FromImage(b)){
   g.SmoothingMode=SmoothingMode.AntiAlias;g.PixelOffsetMode=PixelOffsetMode.HighQuality;
   float w=n*.24f,o=w/2+n*.03f,d=n-2*o;
   using(var p=new Pen(Color.FromArgb(150,150,155),w))g.DrawArc(p,o,o,d,d,-36,252);
   using(var p=new Pen(lit,w))g.DrawArc(p,o,o,d,d,-128,76);
  }
  return b;
 }
 static void SaveIcon(string path){
  int[] sizes={16,20,24,32,48,64,256};
  using(var f=new System.IO.BinaryWriter(System.IO.File.Create(path))){
   f.Write((short)0);f.Write((short)1);f.Write((short)sizes.Length);
   int at=6+16*sizes.Length;var images=new List<byte[]>();
   foreach(int n in sizes)using(var b=Mark(n,Color.White))using(var m=new System.IO.MemoryStream()){
    b.Save(m,System.Drawing.Imaging.ImageFormat.Png);var bytes=m.ToArray();images.Add(bytes);
    f.Write((byte)n);f.Write((byte)n);f.Write((short)0);f.Write((short)1);f.Write((short)32);f.Write(bytes.Length);f.Write(at);at+=bytes.Length;
   }
   foreach(var bytes in images)f.Write(bytes);
  }
 }
}
