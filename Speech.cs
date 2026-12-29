using System;
using System.Collections.Generic;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Automation.Text;
using System.Windows.Forms;

// Speech through the Japanese voices that come with Windows: single kana from the wheel, and highlighted text anywhere.
partial class KanaOrbit {
 const int MostText=4000;
 string voiceName;      // null picks the first of these that is installed
 static readonly string[] preferred={"Sayaka","Haruka","Ayumi"};
 bool slowly;
 dynamic speaker;       // SAPI's SpVoice
 List<KeyValuePair<string,object>> voices;
 volatile bool reading; // finding the highlighted text
 bool aloud;            // the last thing said was highlighted text, not a letter from the wheel

 // Windows keeps its newer voices apart from the classic ones; SAPI can use either.
 List<KeyValuePair<string,object>> Voices(){
  if(voices!=null)return voices;
  voices=new List<KeyValuePair<string,object>>();
  foreach(string root in new[]{@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech_OneCore\Voices",@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech\Voices"})try{
   dynamic category=Activator.CreateInstance(System.Type.GetTypeFromProgID("SAPI.SpObjectTokenCategory"));
   category.SetId(root,false);
   foreach(dynamic token in category.EnumerateTokens("Language=411","")){
    string name=((string)token.GetDescription(0)).Replace("Microsoft ","").Split(' ')[0];
    if(!voices.Exists(v=>v.Key==name))voices.Add(new KeyValuePair<string,object>(name,token));
   }
  }catch(Exception){} // that set is not on this PC
  return voices;
 }
 string CurrentVoice(){
  var all=Voices();
  if(all.Exists(v=>v.Key==voiceName))return voiceName;
  foreach(string p in preferred)if(all.Exists(v=>v.Key==p))return p;
  return all.Count>0?all[0].Key:null;
 }
 // Speaks at once, cutting off anything still being said. False if Windows has no Japanese voice.
 bool Say(string text){
  string name=CurrentVoice();if(name==null)return false;
  try{
   if(speaker==null)speaker=Activator.CreateInstance(System.Type.GetTypeFromProgID("SAPI.SpVoice"));
   Hush();aloud=false;
   dynamic token=Voices().Find(v=>v.Key==name).Value;
   speaker.Voice=token;speaker.Rate=slowly?-4:0;
   speaker.Speak(text,1|2|16); // return immediately, replace what is playing, plain text
   return true;
  }catch(Exception){speaker=null;return false;}
 }
 bool Speaking{get{try{return speaker!=null&&(int)speaker.Status.RunningState==2;}catch(Exception){return false;}}}
 void Hush(){try{if(speaker!=null)speaker.Speak("",1|2);}catch(Exception){speaker=null;}}

 // A single kana is sent as katakana so that は is "ha" and へ is "he", never the particles "wa" and "e".
 static string Sounded(string kana){
  var a=kana.ToCharArray();
  for(int i=0;i<a.Length;i++)if(a[i]>='ぁ'&&a[i]<='ゖ')a[i]=(char)(a[i]+96);
  return new string(a);
 }
 bool CanHear(int h){return !punctuation&&h>=0&&h<=5&&CanUse(h)&&CellAt(h).Text!="っ"&&CellAt(h).Text!="ッ"&&(CurrentVoice()!=null||h<5&&Id==0&&pending=="");}
 // Alone, a kana lasts barely a tenth of a second, so it is drawn out a little to be heard clearly.
 void Hear(int h){
  if(!Say(Sounded(CellAt(h).Text)+"ー")&&h<5&&Id==0)audio[h].Play(); // no Japanese voice: the recorded vowels still work
 }

 static bool IsJapanese(string s){
  foreach(char c in s)if(c>='\u3041'&&c<='\u30FF'||c>='\u3400'&&c<='\u9FFF'||c>='\uFF66'&&c<='\uFF9D')return true;
  return false;
 }
 // The read aloud key: read what is highlighted, or stop if already reading.
 void ReadAloud(){
  if(reading)return;
  if(aloud&&Speaking){Hush();return;}
  if(CurrentVoice()==null){Tell("Windows has no Japanese voice yet. Add Japanese under Settings, Time & language, Speech.");return;}
  reading=true;
  var finder=new Thread(()=>{
   string text=null;try{text=Highlighted();}catch(Exception){}
   try{BeginInvoke((Action)delegate{reading=false;ReadText(text);});}catch(InvalidOperationException){}
  });
  finder.SetApartmentState(ApartmentState.STA);finder.IsBackground=true;finder.Start(); // the clipboard needs STA
 }
 void ReadText(string text){
  text=(text??"").Trim();
  if(preview){var b=System.Text.Encoding.UTF8.GetBytes("read:"+text+"\n");using(var o=Console.OpenStandardOutput())o.Write(b,0,b.Length);}
  if(text==""){Tell("Highlight some Japanese text first.");return;}
  if(!IsJapanese(text)){Tell("There is no Japanese in the highlighted text.");return;}
  if(text.Length>MostText)text=text.Substring(0,MostText);
  if(Say(text))aloud=true;else Tell("The Japanese voice could not start.");
 }

 [DllImport("user32.dll")] static extern uint GetClipboardSequenceNumber();
 [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
 static string Highlighted(){
  try{
   var f=AutomationElement.FocusedElement;object o;
   if(f!=null&&f.Current.IsPassword)return null;
   if(f!=null&&f.TryGetCurrentPattern(TextPattern.Pattern,out o)){
    var s="";foreach(var r in ((TextPattern)o).GetSelection())s+=r.GetText(MostText);
    if(s.Trim()!="")return s;
   }
  }catch(Exception){}
  // Some apps do not say what is highlighted. Ask them to copy it, then put the clipboard back as it was.
  // Ctrl+Insert is used because Ctrl+C would interrupt a program running in a terminal.
  for(int i=0;i<60&&(GetAsyncKeyState(0x10)<0||GetAsyncKeyState(0x11)<0||GetAsyncKeyState(0x12)<0);i++)Thread.Sleep(20);
  var kept=KeepClipboard();if(kept==null)return null;
  uint before=GetClipboardSequenceNumber();
  var keys=new[]{new INPUT{type=1,key=0x11},new INPUT{type=1,key=0x2D,flags=1},new INPUT{type=1,key=0x2D,flags=3},new INPUT{type=1,key=0x11,flags=2}};
  SendInput(4,keys,40);
  for(int i=0;i<25&&GetClipboardSequenceNumber()==before;i++)Thread.Sleep(20);
  if(GetClipboardSequenceNumber()==before)return null;
  Thread.Sleep(30);
  string text=null;
  try{if(Clipboard.ContainsText())text=Clipboard.GetText();}catch(ExternalException){}
  try{if(kept.GetFormats().Length>0)Clipboard.SetDataObject(kept,true,5,40);else Clipboard.Clear();}catch(ExternalException){}
  return text;
 }
 // A full copy of the clipboard, or null if any of it could not be read and so could not be put back.
 static DataObject KeepClipboard(){
  try{
   var kept=new DataObject();var now=Clipboard.GetDataObject();if(now==null)return kept;
   foreach(string format in now.GetFormats(false)){
    object data=now.GetData(format,false);
    if(data!=null)kept.SetData(format,false,data);
   }
   return kept;
  }catch(Exception){return null;}
 }
}
