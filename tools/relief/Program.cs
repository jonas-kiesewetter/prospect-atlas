// SPDX-License-Identifier: Apache-2.0
// Render original cartographic linework from integer decimetre samples.
// The generator has no access to the game, network, textures or user profile.
using System.Buffers.Binary;
using System.IO.Compression;
using System.Diagnostics;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Text;
using static System.MathF;
internal static class Relief {
 const int Size=8065,Edge=1024,Stride=1+Edge*4;
 static readonly float[] H=new float[Size*Size];
 static readonly uint[] crc=new uint[256];
 static void Main(string[] args) {
    if(args.Length<3)throw new ArgumentException("Relief survey.dm detail/Terrain_016 4 [5 6 7]");
    Process.GetCurrentProcess().PriorityClass=ProcessPriorityClass.BelowNormal;
    if(!BitConverter.IsLittleEndian || new FileInfo(args[0]).Length!=Size*Size*2)throw new Exception("Invalid survey");
    for(uint i=0;i<256;i++){
        uint c=i;
        for(int b=0;b<8;b++)c=(c>>1)^((c&1)==1?0xedb88320u:0);
        crc[i]=c;
    }
    Load(args[0]);
    foreach(var level in args.Skip(2).Select(int.Parse)) {
        if(level<4 || level>7)throw new ArgumentException("Level");
        int n=1<<level;
        string folder=Path.Combine(args[1],level.ToString());
        Directory.CreateDirectory(folder);
        var timer=Stopwatch.StartNew();
        var po=new ParallelOptions{MaxDegreeOfParallelism=Math.Min(3,Environment.ProcessorCount)};
        int done=0;
        Parallel.For(0,n*n,po,k=>{
            int x=k%n,y=k/n;
            string file=Path.Combine(folder,$"{x}_{y}.png");
            if(!File.Exists(file)){
                Render(file,x,y,n,level);
            }
            if(Interlocked.Increment(ref done)%128==0) Console.WriteLine($"L{level} {done}/{n*n}, elapsed {timer.Elapsed}");
        });
    }
 }
 static void Load(string file) {
    var values=MemoryMarshal.Cast<byte,short>(File.ReadAllBytes(file));
    // A compact separable binomial filter suppresses decimetre terraces.
    var tmp=new float[Size*Size];
    for(int y=0;y<Size;y++)for(int x=0;x<Size;x++) {
        int i=x+y*Size;
        tmp[i]=(values[x==0?i:i-1]+2*values[i]+values[x==Size-1?i:i+1])*.025f;
    }
    for(int y=0;y<Size;y++)for(int x=0;x<Size;x++) {
        int i=x+y*Size;
        H[i]=(tmp[y==0?i:i-Size]+2*tmp[i]+tmp[y==Size-1?i:i+Size])*.25f;
    }
 }
 [MethodImpl(MethodImplOptions.AggressiveInlining)]
 static float Ramp(float v)=>Min(1,Max(0,v));
 static void Render(string file,int x,int y,int n,int level) {
    float step=(Size-1f)/(n*Edge);
    int contours=level switch {4=>10,5=>5,_=>2};
    var pixels=new byte[Stride*Edge];
    var xs=new int[Edge];var fractions=new float[Edge];
    for(int i=0;i<Edge;i++){
        float sx=(x*Edge+i+.5f)*step;
        xs[i]=(int)sx;fractions[i]=sx-xs[i];
    }
    for(int j=0;j<Edge;j++){
        float sy=(y*Edge+j+.5f)*step;
        int offset=(int)sy*Size;
        float fy=sy-(int)sy;
        int idx=j*Stride+1;
        for(int i=0;i<Edge;i++,idx+=4){
            int k=offset+xs[i];
            float fx=fractions[i],a=H[k],b=H[k+1],c=H[k+Size],d=H[k+Size+1];
            float gx=b-a+fy*((d-c)-(b-a)),gy=c-a+fx*((d-b)-(c-a));
            float height=a+fx*(b-a)+fy*gy;
            float slope=Sqrt(gx*gx+gy*gy);
            float dh=Max(slope*step,.0015f);
            float band=Round(height/contours);
            float dist=Abs(height-band*contours);
            bool major=((int)band%5)==0;
            float visible=Ramp((slope-.006f)*40)*Ramp((contours*(major?5:1)/dh-3.5f)*.3f);
            float line=visible*Ramp((major?1.52f:1.04f)-dist/dh);
            float rim=visible*Ramp((major?2.54f:1.91f)-dist/dh);
            float light=(gx+gy)/Sqrt(1.0f+slope*slope);
            // Quantise low-opacity hill shading. Highlight and shadow inks
            // keep isolines legible above bright terrain and dark valleys.
            float signed=light*39+line*(major?227:169)-rim*(major?101:86);
            int alpha=Math.Min(176,((int)Abs(signed)+4)&~7);
            if(alpha==0)continue;
            bool sun=signed>0;
            pixels[idx]=(byte)(sun?255:9);
            pixels[idx+1]=(byte)(sun?244:27);
            pixels[idx+2]=(byte)(sun?210:42);
            pixels[idx+3]=(byte)alpha;
        }
    }
    using var stream=new MemoryStream();
    using(var z=new ZLibStream(stream,CompressionLevel.Fastest,true))z.Write(pixels);
    using(var output=File.Create(file+".tmp")){
        output.Write(new byte[]{137,80,78,71,13,10,26,10});
        Chunk(output,"IHDR",new byte[]{0,0,4,0,0,0,4,0,8,6,0,0,0});
        Chunk(output,"IDAT",stream.GetBuffer().AsSpan(0,(int)stream.Length));
        Chunk(output,"IEND",ReadOnlySpan<byte>.Empty);
    }
    File.Move(file+".tmp",file);
 }
 static void Chunk(Stream s,string type,ReadOnlySpan<byte> data){
    Span<byte>b=stackalloc byte[4];
    BinaryPrimitives.WriteInt32BigEndian(b,data.Length);s.Write(b);
    var tag=Encoding.ASCII.GetBytes(type);s.Write(tag);s.Write(data);
    uint v=uint.MaxValue;
    foreach(byte x in tag)v=crc[(v^x)&255]^(v>>8);
    foreach(byte x in data)v=crc[(v^x)&255]^(v>>8);
    BinaryPrimitives.WriteUInt32BigEndian(b,~v);s.Write(b);
 }
}
