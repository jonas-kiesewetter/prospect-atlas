using CUE4Parse.UE4.Assets.Exports.Texture;
using CUE4Parse.UE4.Assets;
using CUE4Parse.UE4.Objects.Core.Math;
using CUE4Parse.UE4.Assets.Exports;
using CUE4Parse.UE4.Objects.UObject;
namespace IcarusDataMiner.Miners;
[DefaultEnabled(false)]
internal class VoxelSurvey : IDataMiner {
 public string Name=>"VoxelSurvey";
 public bool Run(IProviderManager pm,Config config,Logger log){
  System.Diagnostics.Process.GetCurrentProcess().PriorityClass=System.Diagnostics.ProcessPriorityClass.BelowNormal;
  var w=pm.WorldDataUtil.Rows.Single(t=>t.Name=="Terrain_016"); var m=w.MinimapData!;
  var ap=pm.AssetProvider; var root=config.OutputDirectory;
  using var file=new StreamWriter(Path.Combine(root,"placements.tsv"));
foreach(var s in w.GeneratedLevels){
 var pkg=(Package)ap.LoadPackage(ap.Files[AssetUtil.GetPackageName(s,"umap")]);
 foreach(var e in pkg.ExportMap){
  if(e.ClassIndex.Name.ToString() is not ("BP_Voxel_GEN_01_C" or "BP_Voxel_GEN_02_C" or "BP_Voxel_GEN_03_C" or "BP_Voxel_GEN_04_C" or "BP_Voxel_GEN_05_C")) continue;
  var obj=e.ExportObject.Value;
  var comp=obj.GetOrDefault<FPackageIndex>("RootComponent").ResolvedObject!.Object!.Value;
  var loc=comp.GetOrDefault<FVector>("RelativeLocation");
  string pool="-";
  if(obj.TryGetValue<IPropertyHolder>(out var value,"ResourcePool"))pool=PropertyUtil.Get<FName>(value,"RowName").Text;
  file.WriteLine($"{pool}\t{loc.X:F2}\t{loc.Y:F2}\t{loc.Z:F2}\t{obj.Name}");
 }
}
  return true;
 }
}
