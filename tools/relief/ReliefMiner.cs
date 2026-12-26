using CUE4Parse.UE4.Assets.Exports.Texture;
using CUE4Parse.UE4.Assets;
using CUE4Parse.UE4.Objects.Core.Math;
using CUE4Parse.UE4.Assets.Exports;
using CUE4Parse.UE4.Objects.UObject;
namespace IcarusDataMiner.Miners;
[DefaultEnabled(false)]
internal class ReliefMiner : IDataMiner {
 public string Name=>"Relief";
 public bool Run(IProviderManager pm,Config config,Logger log){
  System.Diagnostics.Process.GetCurrentProcess().PriorityClass=System.Diagnostics.ProcessPriorityClass.BelowNormal;
  var w=pm.WorldDataUtil.Rows.Single(t=>t.Name=="Terrain_016"); var m=w.MinimapData!;
  var ap=pm.AssetProvider; var root=config.OutputDirectory;
  // Sample landscape elevations at metre grid points. No texture or material leaves the reader.
const int span=8065;
var elevation=new short[span*span]; Array.Fill(elevation,short.MinValue);
int count=0, edges=0, mismatch=0,maxDelta=0;
foreach(var path in w.HeightmapLevels){
 var pkg=(Package)ap.LoadPackage(ap.Files[AssetUtil.GetPackageName(path,"umap")]); 
 var all=pkg.ExportMap;
 var proxy=all.First(e=>e.ClassIndex.Name=="LandscapeStreamingProxy").ExportObject.Value;
 var frame=proxy.GetOrDefault<FPackageIndex>("RootComponent").ResolvedObject!.Object!.Value;
 var scl=frame.GetOrDefault<FVector>("RelativeScale3D");
 var off=frame.GetOrDefault<FVector>("RelativeLocation");
 if(scl.X!=100 || scl.Y!=100 || off.Z!=0) throw new Exception($"Scale {scl}, Offset {off}");
 foreach(var e in all.Where(e=>e.ClassIndex.Name=="LandscapeComponent")){
  var comp=e.ExportObject.Value;
  int sx=comp.GetOrDefault<int>("SectionBaseX")+4032, sy=comp.GetOrDefault<int>("SectionBaseY")+4032;
  var bias=comp.GetOrDefault<FVector4>("HeightmapScaleBias");
  var tex=(UTexture2D)comp.GetOrDefault<FPackageIndex>("HeightmapTexture").ResolvedObject!.Object!.Value;
  int x0=(int)MathF.Round(tex.SizeX*bias.Z), y0=(int)MathF.Round(tex.SizeY*bias.W);
  if(tex.Format.ToString()!="PF_B8G8R8A8" || comp.GetOrDefault<int>("ComponentSizeQuads")!=126 || comp.GetOrDefault<int>("SubsectionSizeQuads")!=63) throw new Exception("unexpected geometry");
  var data=tex.Mips[0].Data.Data!;
  int lo=65536,hi=0;
  for(int j=0;j<=126;j++){
   var row=(y0+j+(j>=63?1:0))*tex.SizeX+x0;
   for(int i=0;i<=126;i++){
    int q=(row+i+(i>=63?1:0))*4;
    int sample=(data[q+2]<<8)|data[q+1];
    lo=Math.Min(lo,sample);hi=Math.Max(hi,sample);
    var dm=(short)MathF.Round((sample-32768)*scl.Z/1280f);
    var target=(sy+j)*span+sx+i;
    if(elevation[target]!=short.MinValue){ edges++; if(elevation[target]!=dm){ mismatch++;maxDelta=Math.Max(maxDelta,Math.Abs(elevation[target]-dm)); dm=(short)((elevation[target]+dm)/2);} }
    else count++;
    elevation[target]=dm;
   }
  }
  if(Math.Abs(comp.GetOrDefault<FBox>("CachedLocalBox").Min.Z-(lo-32768)/128f)>.02)Console.WriteLine($"Check: {comp.GetOrDefault<FBox>("CachedLocalBox")} sampled {(lo-32768)/128f} {(hi-32768)/128f}");
 }
}
Console.WriteLine($"Height samples: {count} of {span*span}, edges: {edges}, mismatched: {mismatch}, max diff {maxDelta} dm");
if(count!=span*span || mismatch>5000)throw new Exception("incomplete coverage");
using var f=File.Create(Path.Combine(root,"survey.dm"));
f.Write(System.Runtime.InteropServices.MemoryMarshal.AsBytes(elevation.AsSpan()));

  return true;
 }
}
