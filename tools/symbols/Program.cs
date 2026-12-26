// Prospect Atlas | Apache-2.0
// Render Google Material Symbols Rounded outlines. No game content is read by this tool.
using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using SkiaSharp;

const string revision = "10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7";
const string origin = "https://raw.githubusercontent.com/google/material-design-icons/" + revision + "/";
const string fontBase = "variablefont/MaterialSymbolsRounded%5BFILL%2CGRAD%2Copsz%2Cwght%5D.";
const int side = 64;
const float margin = 3;
if (args.Length != 3)
    throw new ArgumentException("Expected: Symbols <download cache> <new output directory> <aliases.txt>");
var cache = Directory.CreateDirectory(args[0]).FullName;
var output = Path.GetFullPath(args[1]);
if (Directory.Exists(output) && Directory.EnumerateFileSystemEntries(output).Any())
    throw new IOException("Please use an empty output directory.");
var utf8 = new UTF8Encoding(false);
using var http = new HttpClient();
async Task<string> Source(string file, string sha256) {
    var local = Path.Combine(cache, file);
    var bytes = File.Exists(local)
        ? await File.ReadAllBytesAsync(local)
        : await http.GetByteArrayAsync(origin + (file == "LICENSE" ? file : fontBase + file));
    if (Convert.ToHexString(SHA256.HashData(bytes)) != sha256) throw new InvalidDataException("Checksum mismatch: "+file);
    if (!File.Exists(local)) await File.WriteAllBytesAsync(local, bytes);
    return local;
}
var ttf = await Source("ttf", "7E74E36533CCEE12C2B81E75BFCF3CCF123D3BB7E7E46D65D94445F23DB0C97C");
var codes = await Source("codepoints", "A7404D9E5A1B63F496CF05ACE45D386075886B5A7F123FBA9F29527CB6006FDE");
var license = await Source("LICENSE", "58D1E17FFE5109A7AE296CAAFCADFDBE6A7D176F0BC4AB01E12A689B0499D8BD");
var entries = File.ReadAllLines(codes).Where(line=>line.Length>0).Select(line=>line.Split(' ', StringSplitOptions.RemoveEmptyEntries))
    .ToDictionary(r=>r[0],r=>Convert.ToInt32(r[1],16),StringComparer.Ordinal);
var aliases = File.ReadAllLines(args[2], utf8).Where(l=>!string.IsNullOrWhiteSpace(l) && !l.StartsWith('#'))
    .Select(l=>l.Split(' ',2)).ToDictionary(r=>r[0],r=>r[1],StringComparer.Ordinal);
foreach (var key in aliases.Keys)
    if (!entries.ContainsKey(key)) throw new InvalidDataException($"Unknown source name {key}");
using var face = SKTypeface.FromFile(ttf) ?? throw new InvalidDataException("Missing typeface");
using var font = new SKFont(face, 1024);
using var paint = new SKPaint{Color = SKColors.White, IsAntialias=true, Style=SKPaintStyle.Fill};
using var surface = SKSurface.Create(new SKImageInfo(side,side,SKColorType.Rgba8888,SKAlphaType.Premul));
var canvas = surface.Canvas;
Directory.CreateDirectory(output);
var rows = new List<string>();
var invalid = new List<string>();
foreach (var group in entries.GroupBy(kv=>kv.Value).OrderBy(g=>g.Key)) {
    var id = group.Key.ToString("x", CultureInfo.InvariantCulture);
    var names = group.Select(kv=>kv.Key).OrderBy(n=>n,StringComparer.Ordinal).ToList();
    var main = names.OrderByDescending(aliases.ContainsKey).ThenBy(n=>n.Length).ThenBy(n=>n,StringComparer.Ordinal).First();
    var terms = names.Where(n=>n!=main)
        .Concat(names.SelectMany(n=>aliases.GetValueOrDefault(n,"").Split(' ', StringSplitOptions.RemoveEmptyEntries)))
        .Concat(names.SelectMany(n=>n.Split('_', StringSplitOptions.RemoveEmptyEntries)))
        .Distinct(StringComparer.Ordinal);
    var glyph = font.GetGlyph(group.Key);
    using var path = glyph == 0 ? null : font.GetGlyphPath(glyph);
    if (path == null || path.IsEmpty) { invalid.Add(id+" "+main); continue; }
    var box = path.TightBounds;
    if (box.Width<=0 || box.Height<=0) throw new InvalidDataException("Invalid outline: "+main);
    var scale = (side-2*margin)/Math.Max(box.Width,box.Height);
    canvas.Clear(SKColors.Transparent);
    canvas.Save();
    canvas.Translate(side/2f,side/2f);
    canvas.Scale(scale);
    canvas.Translate(-box.MidX,-box.MidY);
    canvas.DrawPath(path,paint);
    canvas.Restore();
    using var image = surface.Snapshot();
    using var png = image.Encode(SKEncodedImageFormat.Png,100);
    using var stream = File.Open(Path.Combine(output,id+".png"),FileMode.CreateNew,FileAccess.Write);
    png.SaveTo(stream);
    rows.Add(id+"\t"+main+"\t"+string.Join(' ',terms));
}
Console.WriteLine($"{face.FamilyName}: {entries.Count} names, {rows.Count} glyphs, {aliases.Count} localized entries.");
if (invalid.Count>0) throw new InvalidDataException("Missing outlines: "+string.Join(", ",invalid));
if (rows.Count!=4004 || entries.Count!=4304) throw new InvalidDataException("Unexpected source count");
File.WriteAllText(Path.Combine(output,"symbols.tsv"), string.Join('\n',rows)+"\n", utf8);
File.Copy(license,Path.Combine(output,"LICENSE"));
File.WriteAllText(Path.Combine(output,"NOTICE"),"Google Material Symbols Rounded — Apache License 2.0\n"+
    "Source: https://github.com/google/material-design-icons/tree/"+revision+"/variablefont\n"+
    "Changes by Prospect Atlas: white 64 x 64 rasterized outlines, normalized bounds and searchable aliases.\n",utf8);

