using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Security.Cryptography;
using System.Globalization;

namespace WB14.Setup
{
    internal sealed class Log : IDisposable
    {
        internal string FileName { get; private set; }
        private readonly StringBuilder text = new StringBuilder();
        private StreamWriter writer;
        internal static string Home
        {
            get {
                string root = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                Guard.Require(!String.IsNullOrWhiteSpace(root), "无法定位本机用户目录。");
                return Guard.Clean(Path.Combine(root, @"WB14\Installer"));
            }
        }
        internal Log(string home)
        {
            string name = "WB14-" + DateTime.Now.ToString("yyyyMMdd-HHmmss-fff") + "-" +
                          Guid.NewGuid().ToString("N").Substring(0, 8) + ".log";
            foreach (string parent in new[] { home, Path.Combine(Path.GetTempPath(), "WB14") })
            {
                try
                {
                    var dir = Guard.Clean(Path.Combine(parent, "logs"));
                    Guard.Folder(dir);
                    string file = Guard.Under(dir, name);
                    Guard.Require(!Guard.Probe(file, false), "日志文件已存在。");
                    writer = new StreamWriter(
                        new FileStream(file, FileMode.CreateNew, FileAccess.Write, FileShare.Read),
                        new UTF8Encoding(true)) { AutoFlush = true };
                    FileName = file;
                    if (text.Length > 0) writer.Write(text.ToString());
                    break;
                }
                catch (Exception ex)
                {
                    FileName = null;
                    text.AppendLine("无法建立日志 " + ex);
                }
            }
            Write("WB14 安装助手 " + Payload.SetupVersion + " · 玩家版 " + Payload.Version + "  |  " + Environment.OSVersion +
                  "  |  CLR " + Environment.Version + "  |  64 位进程 " + Environment.Is64BitProcess + "  |  " +
                  DateTimeOffset.Now.ToString("o"));
        }
        internal void Write(string value)
        {
            lock (text)
            {
                var line = DateTime.Now.ToString("HH:mm:ss.fff", CultureInfo.InvariantCulture) + "  " + value +
                           Environment.NewLine;
                text.Append(line);
                if (FileName == null) return;
                try
                {
                    writer.Write(line);
                }
                catch (Exception ex)
                {
                    text.AppendLine("写日志失败 " + ex);
                    FileName = null;
                }
            }
        }
        internal void Error(string step, Exception err) { Write("ERROR " + step + Environment.NewLine + err); }
        internal string All
        {
            get {
                lock (text) return text.ToString();
            }
        }
        public void Dispose()
        {
            lock (text)
            {
                try
                {
                    if (writer != null) writer.Dispose();
                }
                catch (IOException)
                {
                }
            }
        }
        internal void Export(string path)
        {
            string file = Guard.Clean(path);
            Guard.Require(file.EndsWith(".log", StringComparison.OrdinalIgnoreCase), "请导出为 .log 文件。");
            Guard.NewFile(file, new UTF8Encoding(true).GetPreamble().Concat(Guard.Utf8.GetBytes(All)).ToArray());
        }
    }

    internal sealed class Change
    {
        internal string Path, Before, After, Reason;
        internal byte[] Bytes;
        internal Change(string path, string before, string after, string reason, byte[] bytes)
        {
            Path = path;
            Before = before;
            After = after;
            Reason = reason;
            Bytes = bytes;
        }
        internal string Record
        {
            get {
                return Before + "\t" + After + "\t" + Path;
            }
        }
    }

    internal sealed class Profile
    {
        internal const string State = "@ownership";
        internal readonly string Root, Dir, Journal, Index, Key;
        internal readonly Payload Pack;
        internal readonly Log Trace;
        private readonly byte[] entropy;
        internal Profile(string root, string home, Payload pack, Log log)
        {
            Root = Guard.ValidateGame(root);
            Pack = pack;
            Trace = log;
            Key = Guard.Hash(Root.ToUpperInvariant());
            Dir = Guard.Under(Guard.Clean(home), "profiles/" + Key.Substring(0, 32));
            Guard.Require(!Dir.StartsWith(Root + "\\", StringComparison.OrdinalIgnoreCase),
                          "备份目录不能位于游戏目录内。");
            Journal = Guard.Under(Dir, "pending.bin");
            Index = Guard.Under(Dir, "managed.bin");
            entropy = Guard.Utf8.GetBytes("WB14-setup-v1/" + Key);
        }
        internal string Destination(string relative)
        {
            if (relative == State) return Index;
            Guard.Require(Pack.Allowed(relative), "不在安装清单中 " + relative);
            return Guard.Under(Root, relative);
        }
        internal bool Pending
        {
            get {
                return Guard.Probe(Journal, false);
            }
        }
        internal byte[] Protect(string text)
        {
            return ProtectedData.Protect(Guard.Utf8.GetBytes(text), entropy, DataProtectionScope.CurrentUser);
        }
        internal string OpenRecord(string path, string expected)
        {
            byte[] bytes = Guard.ReadAll(path, 512 * 1024);
            Guard.Require(Guard.Hash(bytes) == expected, "记录在读取时有变化，请重新检查。");
            return Guard.Utf8.GetString(ProtectedData.Unprotect(bytes, entropy, DataProtectionScope.CurrentUser));
        }
        internal string BackupPath(string hash)
        {
            Guard.Require(Guard.IsHash(hash), "无效的备份摘要。");
            return Guard.Under(Dir, "backup/" + hash + ".bak");
        }
        internal byte[] VerifiedBackup(string hash)
        {
            var data = Guard.ReadAll(BackupPath(hash), 128 * 1024 * 1024);
            Guard.Require(Guard.Hash(data) == hash, "备份校验失败。请保留现场，核对备份 " + hash);
            return data;
        }
        internal void Backup(string file, string hash)
        {
            if (hash == Guard.Missing) return;
            string dest = BackupPath(hash);
            if (Guard.Probe(dest, false))
            {
                Guard.Require(Guard.Digest(dest) == hash, "已有备份被更改 " + dest);
                return;
            }
            var bytes = Guard.ReadAll(file, 128 * 1024 * 1024);
            Guard.Require(Guard.Hash(bytes) == hash, "备份前文件变化 " + file);
            Guard.Folder(Path.GetDirectoryName(dest));
            PublishNew(dest, bytes);
            Guard.Require(Guard.Digest(dest) == hash, "无法验证备份 " + dest);
        }
        internal static void PublishNew(string dest, byte[] bytes)
        {
            // Keep the atomic rename on this volume without appending another
            // 37 characters to a SHA-256 backup or journal filename.
            string temp = Path.Combine(Path.GetDirectoryName(dest), "wb14-" + Guid.NewGuid().ToString("N") + ".tmp");
            Guard.NewFile(temp, bytes);
            Guard.Require(!Guard.Probe(dest, false), "目标文件已出现 " + dest);
            File.Move(temp, dest);
        }
        internal SortedDictionary<string, string> Ownership(string hash)
        {
            var records = new SortedDictionary<string, string>(StringComparer.Ordinal);
            if (hash == Guard.Missing) return records;
            string text = OpenRecord(Index, hash);
            foreach (var line in text.Split('\n'))
            {
                var a = line.Split('\t');
                Guard.Require(a.Length == 2 && Pack.Files.ContainsKey(a[0]) &&
                                  (a[1] == Guard.Missing || Guard.IsHash(a[1])),
                              "安装记录不完整或版本不符，请保留备份。");
                records.Add(a[0], a[1]);
            }
            return records;
        }
        internal static string OwnerText(SortedDictionary<string, string> records)
        {
            return String.Join("\n", records.Select(p => p.Key + "\t" + p.Value));
        }
        internal List<Change> ReadJournal(string hash, out string id)
        {
            var lines = OpenRecord(Journal, hash).Split('\n');
            id = lines[0];
            Guard.Require(lines.Length > 1 && Guard.IsHash(id), "未完成操作记录无效。");
            var seen = new HashSet<string>(Guard.IgnoreCase);
            var list = new List<Change>();
            foreach (string line in lines.Skip(1))
            {
                var a = line.Split('\t');
                Guard.Require(a.Length == 3 && a[0] != a[1] && seen.Add(a[2]) &&
                                  (a[0] == "-" || Guard.IsHash(a[0])) && (a[1] == "-" || Guard.IsHash(a[1])),
                              "未完成操作记录损坏。");
                Destination(a[2]);
                list.Add(new Change(a[2], a[0], a[1], "撤回", null));
            }
            return list;
        }
    }
}
