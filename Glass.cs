using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// Frosted glass. Windows cannot blur behind a shaped window without square corners or a colour cast, so the wheel
// takes a small blurred copy of the screen just before it opens and paints it into the segments. The copy stays in
// memory, is never saved, and is dropped when the wheel closes. It does not update while the wheel is open.
partial class KanaOrbit {
 const int Coarse=6; // the copy is this many times smaller than the screen, which is most of the blur
 bool frosted=true,clear=true; // our setting, and Windows' own transparency setting
 int[] seen;Bitmap frost;TextureBrush frostBrush;Rectangle seenAt;
 bool Glassy{get{return frosted&&clear&&frostBrush!=null;}}

 [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr w);
 [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr w,IntPtr dc);
 [DllImport("gdi32.dll")] static extern int SetStretchBltMode(IntPtr dc,int mode);
 [DllImport("gdi32.dll")] static extern bool StretchBlt(IntPtr to,int x,int y,int w,int h,IntPtr from,int sx,int sy,int sw,int sh,int op);

 // Copy the screen the wheel is about to appear on. Call only while the wheel is not on it.
 void LookBehind(Point at){
  if(!frosted||!clear){DropGlass();return;}
  seenAt=Screen.FromPoint(at).Bounds;
  int w=(seenAt.Width+Coarse-1)/Coarse,h=(seenAt.Height+Coarse-1)/Coarse;
  using(var small=new Bitmap(w,h,PixelFormat.Format32bppRgb)){
   using(var g=Graphics.FromImage(small)){
    IntPtr to=g.GetHdc(),from=GetDC(IntPtr.Zero);
    try{SetStretchBltMode(to,4);StretchBlt(to,0,0,w,h,from,seenAt.X,seenAt.Y,w*Coarse,h*Coarse,0x00CC0020);}
    finally{ReleaseDC(IntPtr.Zero,from);g.ReleaseHdc(to);}
   }
   var d=small.LockBits(new Rectangle(0,0,w,h),ImageLockMode.ReadOnly,PixelFormat.Format32bppRgb);
   seen=new int[w*h];Marshal.Copy(d.Scan0,seen,0,seen.Length);small.UnlockBits(d);
  }
  for(int pass=0;pass<3;pass++){seen=Soften(seen,w,h);seen=Soften(seen,h,w);} // each call also transposes
  ToneGlass();
 }
 static int[] Soften(int[] a,int w,int h){
  const int reach=2;var o=new int[a.Length];
  for(int y=0;y<h;y++){
   int r=0,g=0,b=0,row=y*w;
   for(int i=-reach;i<=reach;i++){int c=a[row+Math.Max(0,Math.Min(w-1,i))];r+=c>>16&255;g+=c>>8&255;b+=c&255;}
   for(int x=0;x<w;x++){
    const int n=2*reach+1;o[x*h+y]=(r/n)<<16|(g/n)<<8|b/n;
    int add=a[row+Math.Min(w-1,x+reach+1)],sub=a[row+Math.Max(0,x-reach)];
    r+=(add>>16&255)-(sub>>16&255);g+=(add>>8&255)-(sub>>8&255);b+=(add&255)-(sub&255);
   }
  }
  return o;
 }
 // Pull the backdrop toward the theme so letters stay readable over anything, white pages included.
 void ToneGlass(){
  if(frostBrush!=null){frostBrush.Dispose();frost.Dispose();frostBrush=null;frost=null;}
  if(seen==null)return;
  int w=(seenAt.Width+Coarse-1)/Coarse,h=seen.Length/w;
  var o=new int[seen.Length];
  for(int i=0;i<o.Length;i++){
   int c=seen[i];double r=c>>16&255,g=c>>8&255,b=c&255,grey=.3*r+.59*g+.11*b;
   o[i]=255<<24|Tone(r,grey)<<16|Tone(g,grey)<<8|Tone(b,grey);
  }
  frost=new Bitmap(w,h,PixelFormat.Format32bppPArgb);
  var d=frost.LockBits(new Rectangle(0,0,w,h),ImageLockMode.WriteOnly,PixelFormat.Format32bppPArgb);
  Marshal.Copy(o,0,d.Scan0,o.Length);frost.UnlockBits(d);
  frostBrush=new TextureBrush(frost,WrapMode.TileFlipXY);
 }
 int Tone(double v,double grey){
  v=grey+(v-grey)*1.5; // a little extra colour, as real frosted glass seems to have
  v=light?255-(255-v)*.6:v*.5;
  return (int)Math.Max(0,Math.Min(255,v));
 }
 // Line the copy up with the screen, whatever the wheel's position and scale.
 void AimGlass(float grow){
  frostBrush.ResetTransform();
  frostBrush.ScaleTransform(Coarse/grow,Coarse/grow);
  float ox=(seenAt.X-(float)Math.Round(posX)-Pixels/2f)/grow,oy=(seenAt.Y-(float)Math.Round(posY)-Pixels/2f)/grow;
  frostBrush.TranslateTransform(ox,oy,MatrixOrder.Append);
 }
 void DropGlass(){seen=null;ToneGlass();}
 void ToggleGlass(){
  frosted=!frosted;
  if(!open)return;
  if(frosted){Hide();DwmFlush();DwmFlush();LookBehind(Center());Show();}else DropGlass();
  Redraw();
 }
}
