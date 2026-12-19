using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;
using System.Security.Cryptography;

namespace WB14.Setup
{
    internal static class Guard
    {
        internal const string GameExe = "MonsterHunterWilds.exe";
        internal const string GamePak = "re_chunk_000.pak";
        internal const string Missing = "-";
        internal static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);
        internal static readonly StringComparer IgnoreCase = StringComparer.OrdinalIgnoreCase;
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern uint GetFileAttributesW(string name);

        internal static void Require(bool ok, string reason)
        {
            if (!ok) throw new InvalidDataException(reason);
        }
        static string Hex(byte[] bytes)
        {
            return BitConverter.ToString(bytes).Replace("-", "").ToLowerInvariant();
        }
        internal static string Hash(byte[] bytes)
        {
            using (var h = SHA256.Create()) return Hex(h.ComputeHash(bytes));
        }
        internal static string Hash(string value) { return Hash(Utf8.GetBytes(value)); }
        internal static bool IsHash(string value) { return Regex.IsMatch(value, @"\A[0-9a-f]{64}\z"); }
        internal static string Clean(string path)
        {
            if (String.IsNullOrWhiteSpace(path)) throw new ArgumentException("请选择游戏安装目录。");
            path = path.Trim().Replace('/', '\\');
            if (path.Length >= 2 && path[0] == '"' && path[path.Length - 1] == '"')
                path = path.Substring(1, path.Length - 2);
            Require(Regex.IsMatch(path, @"\A[A-Za-z]:\\") && !path.Substring(2).Contains(":"),
                    "只支持本机盘符的绝对路径，不能使用网络共享或设备路径。");
            foreach (var part in path.Substring(3).Split('\\'))
                Require(part.IndexOfAny(Path.GetInvalidFileNameChars()) < 0 && !part.EndsWith(".") &&
                            !part.EndsWith(" ") &&
                            !Regex.IsMatch(part, @"(?i)^(con|prn|aux|nul|com\d|lpt\d)(\.|$)"),
                        "目录包含不安全的路径段。");
            Require(path.Length < 260, "路径过长，请使用较短的本机目录。");
            var full = Path.GetFullPath(path).TrimEnd('\\');
            Require(full.Length > 3 && new DriveInfo(Path.GetPathRoot(full)).DriveType != DriveType.Network,
                    "请选择本机目录，不能使用磁盘根目录或网络盘。");
            return full;
        }
        internal static void Relative(string relative)
        {
            Require(!String.IsNullOrEmpty(relative), "清单中的文件名为空。");
            foreach (var part in relative.Split('/'))
                Require(Regex.IsMatch(part, @"\A[A-Za-z0-9_][A-Za-z0-9_. -]*\z") && !part.EndsWith(" ") &&
                            !part.EndsWith(".") &&
                            !Regex.IsMatch(part, @"(?i)^(con|prn|aux|nul|com\d|lpt\d)(\.|$)"),
                        "非法文件名 " + relative);
        }
        internal static string Under(string root, string relative)
        {
            Relative(relative);
            string candidate = Path.Combine(root, relative.Replace('/', '\\'));
            Require(candidate.Length < 260, "路径过长，请使用较短的本机目录。");
            string file = Path.GetFullPath(candidate);
            Require(file.StartsWith(root + "\\", StringComparison.OrdinalIgnoreCase), "目标越界。");
            return file;
        }
        // Windows can report a dangling junction as missing via File.Exists.
        // Check every existing component, including the leaf, before access.
        internal static bool Probe(string file, bool directory)
        {
            var path = Clean(file);
            string part = path.Substring(0, 3);
            foreach (string name in path.Substring(3).Split('\\'))
            {
                part = Path.Combine(part, name);
                uint attrs = GetFileAttributesW(part);
                if (attrs == 0xffffffff)
                {
                    int error = Marshal.GetLastWin32Error();
                    if (error == 2 || error == 3) return false;
                    throw new IOException("无法检查 " + part, new System.ComponentModel.Win32Exception(error));
                }
                Require((attrs & (uint) FileAttributes.ReparsePoint) == 0,
                        "发现符号链接或目录联接，已停止访问 " + part);
                Require(((attrs & (uint) FileAttributes.Directory) != 0) == (directory || part != path),
                        "文件与目录类型冲突 " + part);
            }
            return true;
        }
        internal static void Folder(string path)
        {
            if (!Probe(path, true)) Directory.CreateDirectory(path);
            Require(Probe(path, true), "无法创建目录 " + path);
        }
        internal static byte[] ReadAll(string path, long limit)
        {
            Require(Probe(path, false), "找不到文件 " + path);
            using (var input = File.Open(path, FileMode.Open, FileAccess.Read, FileShare.Read)) return Read(input,
                                                                                                            limit);
        }
        internal static byte[] Read(Stream input, long limit)
        {
            using (var output = new MemoryStream())
            {
                byte[] b = new byte[65536];
                int n;
                while ((n = input.Read(b, 0, b.Length)) != 0)
                {
                    Require(output.Length + n <= limit, "文件超过允许大小，已停止读取。");
                    output.Write(b, 0, n);
                }
                return output.ToArray();
            }
        }
        internal static string Digest(string file)
        {
            if (!Probe(file, false)) return Missing;
            using (var stream = File.Open(file, FileMode.Open, FileAccess.Read, FileShare.Read)) using (
                var h = SHA256.Create())
            {
                Require(stream.Length <= 128 * 1024 * 1024, "目标文件异常大，请手动核对 " + file);
                return Hex(h.ComputeHash(stream));
            }
        }
        internal static bool IsNative(string file, bool dll)
        {
            if (!Probe(file, false)) return false;
            using (var b = new BinaryReader(File.Open(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)))
            {
                if (b.BaseStream.Length < 128 || b.ReadUInt16() != 0x5a4d) return false;
                b.BaseStream.Position = 60;
                int header = b.ReadInt32();
                if (header < 64 || header > b.BaseStream.Length - 26) return false;
                b.BaseStream.Position = header;
                if (b.ReadUInt32() != 0x4550 || b.ReadUInt16() != 0x8664) return false;
                b.BaseStream.Position = header + 22;
                return ((b.ReadUInt16() & 0x2000) != 0) == dll && b.ReadUInt16() == 0x20b;
            }
        }
        internal static string ValidateGame(string path)
        {
            string root = Clean(path);
            if (IgnoreCase.Equals(Path.GetFileName(root), GameExe)) root = Clean(Path.GetDirectoryName(root));
            Require(!IgnoreCase.Equals(Path.GetFileName(root), "MonsterHunterWildsBetatest"),
                    "请选择正式版目录，不支持测试服。");
            var exe = Under(root, GameExe);
            var pak = Under(root, GamePak);
            Require(IsNative(exe, false) && Probe(pak, false),
                    "未找到正式版游戏。请选择同时包含 MonsterHunterWilds.exe 和 re_chunk_000.pak 的文件夹。");
            using (var r = new BinaryReader(File.Open(pak, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)))
                Require(r.BaseStream.Length >= 16 && r.ReadUInt32() == 0x414B504B,
                        "游戏资源标识异常，请核对游戏目录。");
            return root;
        }
        internal static bool Running()
        {
            var list = Process.GetProcessesByName("MonsterHunterWilds");
            foreach (var p in list)
                p.Dispose();
            return list.Length > 0;
        }
        internal static void Stopped()
        {
            Require(!Running(), "游戏仍在运行。请正常退出 Monster Hunter Wilds 后重试。");
        }
        internal static void NewFile(string path, byte[] bytes)
        {
            Require(!Probe(path, false), "目标文件已经存在 " + path);
            using (var f = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                f.Write(bytes, 0, bytes.Length);
                f.Flush(true);
            }
        }
    }

    internal static class Steam
    {
        private static void Library(HashSet<string> roots, string path)
        {
            if (!String.IsNullOrWhiteSpace(path)) roots.Add(path);
        }
        internal static List<string> Find(Log log)
        {
            var result = new List<string>();
            var roots = new HashSet<string>(Guard.IgnoreCase);
            foreach (var key in new[] { @"HKEY_CURRENT_USER\Software\Valve\Steam",
                                        @"HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Valve\Steam",
                                        @"HKEY_LOCAL_MACHINE\SOFTWARE\Valve\Steam" })
            {
                try
                {
                    Library(roots,
                            Registry.GetValue(key, key.StartsWith("HKEY_CURRENT") ? "SteamPath" : "InstallPath",
                                              null) as string);
                }
                catch (Exception ex)
                {
                    log.Error("读取 Steam 注册信息", ex);
                }
            }
            Library(roots,
                    Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "Steam"));
            foreach (var steam in new List<string>(roots))
            {
                try
                {
                    string path = Guard.Under(Guard.Clean(steam), "steamapps/libraryfolders.vdf");
                    if (!Guard.Probe(path, false)) continue;
                    var raw = Guard.Utf8.GetString(Guard.ReadAll(path, 4 * 1024 * 1024));
                    foreach (Match m in Regex.Matches(raw, @"(?im)^\s*""(?:path|\d+)""\s+""([^""]+)"""))
                        Library(roots, m.Groups[1].Value.Replace(@"\\", @"\"));
                }
                catch (Exception ex)
                {
                    log.Error("读取 Steam 库", ex);
                }
            }
            foreach (string lib in roots)
            {
                try
                {
                    var root = Guard.Clean(lib);
                    string name = "MonsterHunterWilds";
                    var manifest = Guard.Under(root, "steamapps/appmanifest_2246340.acf");
                    if (Guard.Probe(manifest, false))
                    {
                        var m = Regex.Match(Guard.Utf8.GetString(Guard.ReadAll(manifest, 4 * 1024 * 1024)),
                                            @"(?im)^\s*""installdir""\s+""([^""/\\]+)""");
                        if (m.Success) name = m.Groups[1].Value;
                    }
                    var path = Guard.Under(root, "steamapps/common/" + name);
                    if (Guard.Probe(path, true) && !result.Exists(p => Guard.IgnoreCase.Equals(p, path)))
                        result.Add(Guard.ValidateGame(path));
                }
                catch (Exception ex)
                {
                    log.Error("确认 Steam 游戏目录", ex);
                }
            }
            log.Write("Steam 正式版候选数 " + result.Count);
            return result;
        }
    }
}
