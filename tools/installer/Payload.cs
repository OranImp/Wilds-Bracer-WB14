using System;
using System.IO;
using System.Reflection;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.IO.Compression;
using System.Web.Script.Serialization;

namespace WB14.Setup
{
    internal sealed class Payload
    {
        internal const string SetupVersion = "1.2.0";
        internal const string Version = "2.0.0";
        internal const string PlayerSha = "3c4e358f511d55efc1bb3a218866f7474c4bcd8aa15e1ef59d28fa674fe0fe0c";
        internal const string ManifestSha = "5e861fa131526e7161e9b3731bfa1fd54dbcd5f4d23c7ce505d1ed3d391f33f8";
        internal const string P0MainSha = "9c3a228a38151fdb0f645905794d23a6b4bea8bb16fb40a11f595ebf61d9f6aa";
        internal const string InitialMainSha = "1806ed6813ba22d7d720d5d28f518e0396577f2f4b6313c56ad7040a5fc07bb3";
        internal const string AscSha = "724b1a5ebf1cf8c2693ce9714f461f51f260a990374fd816a2435514ffd277f9";
        internal const string IndexSha = "b8efe8a09daaf03c38f3d5624eb84742dbe40c07e3ad3e12715e19d1fcc1dec0";
        internal const string D2DHash = "0b64586c8e7903eb9cabd4b5c30c0544b528e3898aed9e44cb8f37e14246aa94";
        internal const string Main = "reframework/autorun/wb14_all_weapons_boost.lua";
        internal const string Engine = "reframework/autorun/wb14/wp09_engine.lua";
        internal const string Ref = "dinput8.dll";
        internal const string D2D = "reframework/plugins/reframework-d2d.dll";
        internal const string Config = "re2_fw_config.txt";
        internal readonly Dictionary<string, string> Files = new Dictionary<string, string>(Guard.IgnoreCase);
        internal readonly Dictionary<string, string> Asc = new Dictionary<string, string>(Guard.IgnoreCase);
        internal readonly Dictionary<string, byte[]> Data = new Dictionary<string, byte[]>(Guard.IgnoreCase);
        internal bool Allowed(string key)
        {
            return Files.ContainsKey(key) || Asc.ContainsKey(key) || key == Ref || key == D2D || key == Config;
        }
        internal static byte[] Resource(string key, string hash)
        {
            using (var source = Assembly.GetExecutingAssembly().GetManifestResourceStream(key))
            {
                Guard.Require(source != null, "缺少内置资源 " + key);
                var bytes = Guard.Read(source, 32 * 1024 * 1024);
                Guard.Require(Guard.Hash(bytes) == hash, "内置资源校验失败，请重新下载助手。文件 " + key);
                return bytes;
            }
        }
        internal Payload()
        {
            byte[] data = Resource("player.zip", PlayerSha);
            var manifest = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(
                Guard.Utf8.GetString(Resource("manifest.json", ManifestSha)));
            var hashes = (Dictionary<string, object>) manifest["files"];
            var packages = (Dictionary<string, object>) manifest["packages"];
            string name = "WB14-L0-" + Version + ".zip";
            Guard.Require((string) manifest["version"] == Version && (string) manifest["player_build"] == Version &&
                              packages.Count == 1 && packages.ContainsKey(name) && (string) packages[name] == PlayerSha &&
                              (bool) manifest["standalone"] && !manifest.ContainsKey("required_ascendance") &&
                              (string) manifest["optional_ascendance"] == AscSha,
                          "玩家版清单版本不同。");
            foreach (var line in Guard.Utf8.GetString(Resource("asc.sha256", IndexSha)).Split('\n'))
            {
                if (line.Length == 0) continue;
                string file = line.Substring(66);
                Guard.Relative(file);
                Asc.Add(file, line.Substring(0, 64));
            }
            using (var z = new ZipArchive(new MemoryStream(data, false), ZipArchiveMode.Read))
            {
                foreach (var item in z.Entries)
                {
                    string p = item.FullName;
                    Guard.Relative(p);
                    var content = Unpack(item, 40 * 1024 * 1024);
                    var sha = Guard.Hash(content);
                    Guard.Require(hashes.ContainsKey(p) && (string) hashes[p] == sha, "安装包文件不匹配 " + p);
                    if (p == "modinfo.ini") continue;
                    Guard.Require(!Allowed(p) && (p.StartsWith("reframework/", StringComparison.Ordinal) ||
                                                  p.StartsWith("natives/", StringComparison.Ordinal)),
                                  "非玩家文件 " + p);
                    Files.Add(p, sha);
                    Data.Add(p, content);
                }
            }
            Guard.Require(Files.Count == 281 && hashes.Count == 282 && Asc.Count == 34 &&
                              Files.ContainsKey(Main) && Files.ContainsKey(Engine),
                          "安装包不完整。");
        }
        private static byte[] Unpack(ZipArchiveEntry item, long limit)
        {
            Guard.Require(item.Length > 0 && item.Length <= limit, "压缩文件大小异常 " + item.FullName);
            using (var stream = item.Open())
            {
                var bytes = Guard.Read(stream, limit);
                Guard.Require(bytes.LongLength == item.Length, "压缩文件长度变化。");
                return bytes;
            }
        }
        // Only extract manifest entries from the exact 1.20 FMM archive into memory.
        // No archive path is ever turned into a write destination.
        internal Dictionary<string, byte[]> AscSource(string path, Log log)
        {
            var raw = Guard.ReadAll(path, 43403111);
            string hash = Guard.Hash(raw);
            log.Write("1.20 来源 " + path + " SHA-256 " + hash);
            Guard.Require(hash == AscSha, "请选择原作者未经改动的 Ascendance Long Sword 1.20 FMM ZIP。");
            var parts = new Dictionary<string, byte[]>();
            using (var z = new ZipArchive(new MemoryStream(raw, false), ZipArchiveMode.Read))
            {
                foreach (var e in Asc)
                {
                    var entry = z.GetEntry("Ascendance Long Sword/" + e.Key);
                    Guard.Require(entry != null, "1.20 缺少文件 " + e.Key);
                    var bytes = Unpack(entry, 64 * 1024 * 1024);
                    Guard.Require(Guard.Hash(bytes) == e.Value, "1.20 文件校验失败 " + e.Key);
                    parts.Add(e.Key, bytes);
                }
            }
            return parts;
        }
        // A single script can survive a partial update. Only label the pair, never grant permission to replace it.
        internal static string PreviousScripts(string entry, string engine)
        {
            if (entry == "d438838b114c85eda9ce44c16c1c968f3d1b736ac9038df381e04b262c81e599" &&
                engine == "750ec2dd92741a5c9aa2df53a4cdca9075d1cefb6ac004ebd758b341e0c2ad95")
                return "rc.6-hotfix.8";
            if (entry == "778dd0ccdce32676e4874bf10bb5b70258dc87946b0e600b054825501e096fb0" &&
                engine == "5bdda9d59caaae373a83fd1b00b30fc7ad74641647554dfb7407313e76076861")
                return "rc.6-hotfix.9";
            if (entry == "8851aee968c8efd115f168d957ae8437b10a73f6e0276896aca41d815ea99ce2" &&
                engine == "b24d335bcd06c528e0e1a662c91e7db05b6ac2a909f9aaabf6154970c952c3ac")
                return "rc.6-hotfix.10";
            return null;
        }
        internal static bool Known(string key, string hash)
        {
            return key == Ref ? RefBuilds.Trusted.ContainsKey(hash) : key == D2D && hash == D2DHash;
        }
        internal static byte[] Library(string file, string key, Log log)
        {
            var data = Guard.ReadAll(file, 96 * 1024 * 1024);
            string name = Path.GetFileName(key);
            string revision = null;
            if (file.EndsWith(".zip", StringComparison.OrdinalIgnoreCase))
            {
                using (var z = new ZipArchive(new MemoryStream(data, false), ZipArchiveMode.Read))
                {
                    Guard.Require(z.Entries.Count <= 2048, "压缩包项目太多，请选择独立的 DLL。");
                    var items =
                        z.Entries.Where(x => Guard.IgnoreCase.Equals(Path.GetFileName(x.FullName), name)).ToList();
                    Guard.Require(items.Count == 1, "请提供仅含一个 " + name + " 的前置包，或指定对应 DLL。");
                    Guard.Relative(items[0].FullName.Replace('\\', '/'));
                    if (key == Ref)
                    {
                        var metadata = z.Entries
                                           .Where(x => Guard.IgnoreCase.Equals(Path.GetFileName(x.FullName),
                                                                               RefBuilds.RevisionFile))
                                           .ToList();
                        Guard.Require(metadata.Count <= 1, "前置包包含重复的 REFramework 版本文件。");
                        if (metadata.Count == 1)
                        {
                            revision = RefBuilds.ParseRevision(Guard.Utf8.GetString(Unpack(metadata[0], 256)));
                            Guard.Require(revision != null, "前置包中的 REFramework 版本文件无效。");
                        }
                    }
                    data = Unpack(items[0], 64 * 1024 * 1024);
                }
            }
            string hash = Guard.Hash(data);
            log.Write(name + " 来源 " + file + " SHA-256 " + hash);
            Guard.Require(Known(key, hash),
                          name + " 与助手已核验的版本不符。请按原作者说明手动安装适合当前游戏的版本。");
            if (key == Ref)
            {
                var expected = RefBuilds.Trusted[hash];
                Guard.Require(revision == null || expected == revision,
                              "前置包中的 REFramework 版本与 DLL 不一致。");
                log.Write("前置包已核验 " + RefBuilds.Label(expected) + " " + expected);
            }
            return data;
        }
    }

    internal sealed class LoaderSetting
    {
        internal bool Enabled;
        internal byte[] Updated;
        internal string Description;
        internal static LoaderSetting Read(byte[] bytes)
        {
            var result = new LoaderSetting();
            byte[] data = bytes ?? new byte[0];
            Encoding codec = Guard.Utf8;
            int offset = 0;
            if (data.Length >= 3 && data[0] == 239 && data[1] == 187 && data[2] == 191)
                offset = 3;
            else if (data.Length >= 2 && data[0] == 255 && data[1] == 254)
            {
                codec = new UnicodeEncoding(false, false, true);
                offset = 2;
            }
            else if (data.Length >= 2 && data[0] == 254 && data[1] == 255)
            {
                codec = new UnicodeEncoding(true, false, true);
                offset = 2;
            }
            try
            {
                string text = codec.GetString(data, offset, data.Length - offset);
                if (text.Contains("\0")) throw new DecoderFallbackException();
                string nl = text.Contains("\r\n") ? "\r\n" : "\n";
                const string field = "LooseFileLoader_Enabled";
                var matches = Regex.Matches(text, @"(?im)^[ \t]*" + field + @"\b[^\n]*");
                string next;
                if (matches.Count == 0)
                {
                    next = text + ((text.Length == 0 || text.EndsWith("\n")) ? "" : nl) + field + "=true" + nl;
                    result.Description = bytes == null ? "配置缺失" : "未设置";
                }
                else
                {
                    var m =
                        Regex.Match(matches[0].Value, @"(?i)^[ \t]*" + field +
                                                          @"[ \t]*=[ \t]*(true|false)[ \t]*(?:[;#][^\r]*)?\r?$");
                    if (!m.Success || matches.Count != 1)
                    {
                        result.Description = "配置重复或格式异常，请手动检查";
                        return result;
                    }
                    var value = m.Groups[1];
                    if (Guard.IgnoreCase.Equals(value.Value, "true"))
                    {
                        result.Enabled = true;
                        result.Description = "已启用";
                        return result;
                    }
                    int start = matches[0].Index + value.Index;
                    next = text.Substring(0, start) + "true" + text.Substring(start + value.Length);
                    result.Description = "已关闭";
                }
                result.Updated = data.Take(offset).Concat(codec.GetBytes(next)).ToArray();
            }
            catch (DecoderFallbackException)
            {
                result.Description = "无法识别编码，请手动检查";
            }
            return result;
        }
    }
}
