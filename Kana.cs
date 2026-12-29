using System;
using System.Collections.Generic;

// Kana tables, romaji parsing, and what each slice of the wheel currently holds.
partial class KanaOrbit {
 static string[] rows={"あいうえお","かきくけこ","さしすせそ","たちつてと","なにぬねの","はひふへほ","まみむめも","や ゆ よ","らりるれろ","わ   を","ゔ    ","がぎぐげご","ざじずぜぞ","だぢづでど","","ばびぶべぼ","ぱぴぷぺぽ","ぁぃぅぇぉ","ゃ ゅ ょ","  っ  "};
 static string[] sounds={"a i u e o","ka ki ku ke ko","sa shi su se so","ta chi tsu te to","na ni nu ne no","ha hi fu he ho","ma mi mu me mo","ya - yu - yo","ra ri ru re ro","wa - - - wo","vu - - - -","ga gi gu ge go","za ji zu ze zo","da ji zu de do","","ba bi bu be bo","pa pi pu pe po","a i u e o","ya - yu - yo","- - tsu - -"};
 static readonly string[] codes={"","k","s","t","n","h","m","y","r","w","v","g","z","d","","b","p","small","small","small"};
 static readonly string[] pitch={"a","i","u","e","o"};
 const string symbols="「！…？」・ー。、〜";
 static readonly string[] hints={"open","bang","dots","ask","close","dot","long","stop","comma","wave"};

 int row,variant;
 bool kata,punctuation,afterNN;
 string pending="";
 readonly Dictionary<string,string> kana=new Dictionary<string,string>();
 readonly HashSet<string> prefixes=new HashSet<string>();

 // Table index for a row and its marks: 0 plain, 1 dakuten, 2 handakuten, 3 small. -1 if it has none.
 static int Index(int r,int v){
  if(v==0)return r;
  if(v==1)return r==5?15:r==0?10:r>=1&&r<=3?r+10:-1;
  if(v==2)return r==5?16:-1;
  return r==0?17:r==7?18:r==3?19:-1;
 }
 int Id{get{return Index(row,variant);}}
 int NextVariant{get{int v=variant;do{v=(v+1)%4;}while(Index(row,v)<0);return v;}}
 string Glyph(string s){
  if(!kata)return s;
  var a=s.ToCharArray();
  for(int i=0;i<a.Length;i++)if(a[i]>='ぁ'&&a[i]<='ゖ')a[i]=(char)(a[i]+96);
  return new string(a);
 }
 // Dictionary convention: hiragana readings are lowercase, katakana readings uppercase.
 string Roman(string s){return kata?s.ToUpperInvariant():s;}

 class Cell {
  public string Text="",Label="";
  public bool Enabled=true,Quiet,HintOnly;
  public float Size=1;
  public bool Same(Cell o){return o!=null&&Text==o.Text&&Label==o.Label&&Enabled==o.Enabled&&Quiet==o.Quiet;}
 }
 Cell CellAt(int h){
  if(h>=10){
   int i=h-10;bool on=i==row;
   string line=rows[on?Id:i];
   string label=on&&pending.Length>0?pending:codes[on?Id:i];
   return new Cell{Text=Glyph(line.Trim().Substring(0,1)),Label=Roman(label==""?"a":label)};
  }
  if(punctuation)return new Cell{Text=symbols[h].ToString(),Label=hints[h],HintOnly=true};
  if(h<5){
   var c=new Cell();string v;
   if(pending.Length>0){
    c.Enabled=kana.TryGetValue(pending+pitch[h],out v);
    if(c.Enabled){c.Text=Glyph(v);c.Label=Roman(pending+pitch[h]);}
   }else{
    c.Text=Glyph(rows[Id][h].ToString()).Trim();c.Enabled=c.Text!="";
    if(c.Enabled)c.Label=Roman(sounds[Id].Split(' ')[h]);
   }
   if(c.Text.Length>1)c.Size=.72f;
   return c;
  }
  if(h==5)return new Cell{Text=Glyph("ん"),Label=Roman("n")};
  if(h==6)return new Cell{Text="ー",Label="long",Quiet=true,HintOnly=true,Size=.8f};
  if(h==7)return new Cell{Text="!?",Label="symbols",Quiet=true,HintOnly=true,Size=.8f};
  if(h==8)return new Cell{Text="、",Label="comma",Quiet=true,HintOnly=true};
  int next=NextVariant;
  if(next==variant)return new Cell{Text="゛",Enabled=false,Quiet=true,HintOnly=true};
  if(next==0)return new Cell{Text=Glyph(rows[row].Substring(0,1)),Label="plain",Quiet=true,HintOnly=true,Size=.72f};
  return new Cell{Text=next==1?"゛":next==2?"゜":"小",Label=next==3?"small":"marks",Quiet=true,HintOnly=true,Size=next==3?.72f:1.15f};
 }

 void Define(string key,string value){
   kana[key]=value;
   for(int i=1;i<key.Length;i++)prefixes.Add(key.Substring(0,i));
 }
 void InitMap(){
   string[] codes={"","k","s","t","n","h","m","y","r","w","v","g","z","d","","b","p","x","xy","xt"};
   for(int j=0;j<rows.Length;j++)for(int i=0;i<rows[j].Length;i++){
     char c=rows[j][i];if(c==' ')continue;
     Define(codes[j]+pitch[i],c.ToString());
   }
   string[] extras={"qaくぁ","qiくぃ","quく","qeくぇ","qoくぉ","laぁ","liぃ","luぅ","leぇ","loぉ","wiうぃ","weうぇ","shiし","chiち","tsuつ","fuふ","jiじ","nnん","xtsuっ","vuゔ","jaじゃ","juじゅ","joじょ","sheしぇ","cheちぇ","jeじぇ","faふぁ","fiふぃ","feふぇ","foふぉ","vaゔぁ","viゔぃ","veゔぇ","voゔぉ"};
   foreach(string pair in extras){int i=0;while(pair[i]<128)i++;Define(pair.Substring(0,i),pair.Substring(i));}
   string[] combos={"kyき","gyぎ","shし","syし","chち","tyち","nyに","hyひ","byび","pyぴ","myみ","ryり","zyじ","jyじ","dyぢ"};
   foreach(string combo in combos)for(int i=0;i<3;i++)Define(combo.Substring(0,2)+"auo"[i],combo.Substring(2)+"ゃゅょ"[i]);
 }
 string Parse(char ch){
   string result="";if(afterNN){if("aiueoy".IndexOf(ch)>=0)pending="n";afterNN=false;}
   if(pending=="n"&&"aiueoyn".IndexOf(ch)<0){result="ん";pending="";}
   if(pending.Length==1&&pending[0]==ch&&"kstpgzdbhmrfjc".IndexOf(ch)>=0){return "っ";}
   string seq=pending+ch;
   if(!kana.ContainsKey(seq)&&!prefixes.Contains(seq))seq=ch.ToString();
   string found;
   if(kana.TryGetValue(seq,out found)){afterNN=seq=="nn";pending="";result+=found;}
   else pending=prefixes.Contains(seq)?seq:"";
   return result;
 }
 // Point the wheel at the row the unfinished romaji belongs to.
 void SelectPrefix(){
  if(pending.Length==0)return;
  variant=0;row=0;
  int idx="akstnhmyrw".IndexOf(pending[0]);
  if(idx>=0)row=idx;
  switch(pending[0]){
   case 'q':row=1;break;
   case 'l':variant=3;break;
   case 'c':row=3;break;
   case 'f':row=5;break;
   case 'j':case 'z':row=2;variant=1;break;
   case 'g':row=1;variant=1;break;
   case 'd':row=3;variant=1;break;
   case 'b':row=5;variant=1;break;
   case 'p':row=5;variant=2;break;
   case 'v':variant=1;break;
   case 'x':row=pending.StartsWith("xy")?7:pending.StartsWith("xt")?3:0;variant=3;break;
  }
 }
 // Move the wheel to a kana that was just typed and return its slot, or -1.
 int Reveal(string typed){
  string t=typed.TrimStart('っ');
  if(t.Length>1)t=t.TrimStart('ん');
  if(t.Length==0)return -1;
  if(t=="ん")return 5;
  if(t=="ー")return 6;
  int slot=-1;
  for(int r=0;r<10&&slot<0;r++)for(int v=0;v<4&&slot<0;v++){
   int id=Index(r,v);if(id<0)continue;
   int at=rows[id].IndexOf(t[0]);if(at<0)continue;
   row=r;variant=v;slot=at;
  }
  if(t.Length>1){
   char last=t[t.Length-1];
   for(int id=17;id<19;id++){int at=rows[id].IndexOf(last);if(at>=0)slot=at;}
  }
  return slot;
 }
 void Verify(){
   foreach(var example in new[]{"suす","sushiすし","nekoねこ","konnichihaこんにちは","kyaきゃ","gakkouがっこう","tsukiつき","kanjiかんじ","fuふ","nnaんな","konnichiwaこんにちわ","nihonngoにほんご","konnbanhaこんばんは","hiraganaひらがな","katakanaかたかな","nnん","aあ","paぱ","chiち","mizuみず","oお","jikanじかん"}){
    afterNN=false;pending="";string answer="";int j=0;
    while(example[j]<128)answer+=Parse(example[j++]);
    if(pending=="n"){answer+="ん";pending="";}
    if(answer!=example.Substring(j))throw new Exception("Mapping failed "+example+" got "+answer);
   }
   pending="";Parse('s');SelectPrefix();if(row!=2||Parse('u')!="す")throw new Exception("su");
   kata=true;if(Glyph("す")!="ス")throw new Exception("katakana");kata=false;
   if(Reveal("じゃ")!=0||row!=2||variant!=1)throw new Exception("reveal ja");
   if(Reveal("ん")!=5||Reveal("ぽ")!=4||row!=5||variant!=2)throw new Exception("reveal po");
   if(Reveal("っ")!=-1)throw new Exception("reveal tsu");
   row=variant=0;
 }
}
