using System;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;

namespace WB14.Setup
{
    internal sealed partial class MainWindow
    {
        protected override bool ShowWithoutActivation
        {
            get {
                return true;
            }
        }
        internal void Inspect(string root, Plan result, string output)
        {
            game.Text = "\"" + Path.Combine(root, Guard.GameExe) + "\"";
            Guard.Require(Guard.ValidateGame(game.Text) == root, "quoted exe");
            Guard.Require(game.Enabled && !game.ReadOnly, "manual path");
            ShowPlan(result);
            Guard.Require(game.Text == root && install.Enabled && remove.Enabled,
                          "manual selection allows preview");
            ShowInTaskbar = false;
            Opacity = 0;
            StartPosition = FormStartPosition.Manual;
            Location = new Point(-18000, -18000);
            Show();
            Application.DoEvents();
            for (int index = 0; index < 3; index++)
            {
                SelectTab(index);
                PerformLayout();
                Application.DoEvents();
                Refresh();
                using (var bitmap = new Bitmap(Width, Height))
                {
                    DrawToBitmap(bitmap, new Rectangle(Point.Empty, bitmap.Size));
                    bitmap.Save(Path.Combine(output, "preview-" + index + ".png"));
                }
            }
            Hide();
            replace.Checked = loader.Checked = include.Checked = true;
            asc.Text = refPath.Text = d2d.Text = Path.Combine(output, "source.zip");
            game.Text = root + "2";
            Guard.Require(!replace.Checked && !loader.Checked && !include.Checked &&
                              asc.Text.Length + refPath.Text.Length + d2d.Text.Length == 0,
                          "clear previous choices");
            Guard.Require(last == null && !install.Enabled && !remove.Enabled, "stale manual selection");
        }
    }

    internal static class Tests
    {
        [STAThread]
        public static int Main(string[] args)
        {
            try
            {
                string home = args[0], root = args[1], mode = args[2];
                Guard.Require(File.ReadAllText(Path.Combine(home, "fixture")) == root &&
                                  Guard.Clean(root) == root &&
                                  Path.GetDirectoryName(home) == Path.GetDirectoryName(root) &&
                                  new FileInfo(Path.Combine(root, Guard.GameExe)).Length == 512,
                              "sandbox only");
                var pack = new Payload();
                using (var log = new Log(home))
                {
                    var p = new Profile(root, home, pack, log);
                    if (mode == "preview")
                    {
                        Application.EnableVisualStyles();
                        Application.SetCompatibleTextRenderingDefault(false);
                        using (var view = new MainWindow(home, log, pack))
                            view.Inspect(root, Plan.Build(p, new Options()), home);
                        Console.WriteLine("PASS editable game path and selection invalidation");
                        return 0;
                    }
                    else
                        Run(p, mode, args.Skip(3).ToArray());
                    Console.WriteLine("PASS " + mode + "  " + count + " checks");
                    return 0;
                }
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine(ex);
                return 1;
            }
        }
        static int count;
        static void Check(bool value, string name)
        {
            if (!value) throw new Exception("Failed: " + name);
            count++;
        }
        static void Reject(Action action, string expected)
        {
            try
            {
                action();
            }
            catch (Exception ex)
            {
                if (!ex.Message.Contains(expected)) throw;
                count++;
                return;
            }
            throw new Exception("Did not reject: " + expected);
        }
        static void ChangeFile(string path, byte[] data)
        {
            Guard.Folder(Path.GetDirectoryName(path));
            if (Guard.Probe(path, false)) File.Delete(path);
            if (data != null) Guard.NewFile(path, data);
        }
        static void Put(Profile p, string key, string value)
        {
            ChangeFile(p.Destination(key), value == null ? null : Guard.Utf8.GetBytes(value));
        }
        static void Restore(Profile p, string key) { ChangeFile(p.Destination(key), p.Pack.Data[key]); }
        static void Verify(Profile p, string key, string value)
        {
            Check(Guard.Digest(p.Destination(key)) == (value == null ? Guard.Missing : Guard.Hash(value)), key);
        }
        static Plan Preview(Profile p, Mode m, bool replace = false, bool include = false)
        {
            return Plan.Build(p, new Options { Mode = m, Replace = replace, IncludeExisting = include });
        }
        static void Apply(Plan plan) { Transaction.Apply(plan, Program.Silent); }
        static void Core(Profile p, string baseDir)
        {
            Check(p.Pack.Files.Count == 281 && p.Pack.Asc.Count == 34 && !p.Pack.Allowed("modinfo.ini"),
                  "payload");
            string deep = Path.Combine(baseDir, new string('u', 244 - baseDir.Length - 70));
            Guard.Folder(deep);
            string backup = Path.Combine(deep, new string('a', 64) + ".bak");
            Profile.PublishNew(backup, new byte[] { 17 });
            Check(backup.Length == 244 && File.ReadAllBytes(backup).Single() == 17,
                  "deep profile backup does not append a GUID to the final name");
            Reject(() => Guard.Clean(backup + new string('x', 16)), "路径过长");
            Check(Guard.ValidateGame("  \"" + p.Root + "\\\" ") == p.Root, "quoted directory");
            Check(Guard.ValidateGame(p.Root.Replace('\\', '/') + "/" + Guard.GameExe) == p.Root,
                  "slashes and exe");
            Check(Guard.ValidateGame(p.Root.ToLowerInvariant()) == p.Root.ToLowerInvariant(), "case");
            foreach (var path in new[] { "..\\bad", @"\\server\share", @"\\?\X:\device", p.Root + ":stream" })
                Reject(() => Guard.Clean(path), "绝对路径");
            foreach (var path in new[] { p.Root + "\\..", p.Root + "\\con", p.Root + "\\bad*", p.Root + "\"" })
                Reject(() => Guard.Clean(path), "不安全");
            foreach (var path in new[] { "../outside", "natives/../file", "c:/drive", @"data\foo", "x:stream",
                                         "nul.txt" })
                Reject(() => Guard.Under(p.Root, path), "非法文件名");
            Reject(() => p.Destination("savegame.bin"), "不在安装清单中");
            Reject(() => p.Destination("reframework/data/wb14_all_config.json"), "不在安装清单中");
            Reject(() => Guard.ValidateGame(baseDir), "未找到正式版");
            Reject(() => Guard.ValidateGame(Path.Combine(baseDir, "MonsterHunterWildsBetatest")), "测试服");
            Reject(() => Program.Command(new[] { "scan", "--game", p.Root, "--apply" }, baseDir, p.Trace, p.Pack),
                   "只读");
            Reject(() => Program.Command(new[] { "install", "--game", p.Root, "--game", p.Root }, baseDir, p.Trace,
                                         p.Pack),
                   "重复");
            Reject(() => Program.Command(new[] { "install", "--include-existing" }, baseDir, p.Trace, p.Pack),
                   "仅用于卸载");
            Reject(() => Program.Command(new[] { "uninstall", "--loader" }, baseDir, p.Trace, p.Pack), "前置选项");
            Reject(() => Program.Command(new[] { "uninstall", "--replace" }, baseDir, p.Trace, p.Pack),
                   "仅用于安装");
            Reject(() => Program.Command(new[] { "install", "--game", "--apply" }, baseDir, p.Trace, p.Pack),
                   "缺少选项");
            Check(LoaderSetting.Read(null).Description == "配置缺失", "config absent");
            const string key = "LooseFileLoader_Enabled";
            string cfg = "custom=α\r\n  " + key + " = false   # keep\r\nOther=true\r\n";
            foreach (var codec in new System.Text.Encoding[] { Guard.Utf8, new System.Text.UTF8Encoding(true),
                                                               System.Text.Encoding.Unicode,
                                                               System.Text.Encoding.BigEndianUnicode })
            {
                var before = codec.GetPreamble().Concat(codec.GetBytes(cfg)).ToArray();
                var after = codec.GetPreamble().Concat(codec.GetBytes(cfg.Replace("false", "true"))).ToArray();
                var result = LoaderSetting.Read(before);
                Check(!result.Enabled && result.Updated.SequenceEqual(after), "encoding, comments and CRLF");
                Check(LoaderSetting.Read(after).Enabled && LoaderSetting.Read(after).Updated == null, "enabled");
            }
            Check(Guard.Utf8.GetString(LoaderSetting.Read(Guard.Utf8.GetBytes("x=1")).Updated) ==
                      "x=1\n" + key + "=true\n",
                  "missing key");
            Check(LoaderSetting.Read(Guard.Utf8.GetBytes(key + "=false\n" + key + "=true")).Updated == null,
                  "duplicate keys");
            Check(LoaderSetting.Read(Guard.Utf8.GetBytes(key + "=maybe")).Updated == null, "unsupported config");
            Check(LoaderSetting.Read(new byte[] { 255, 42, 0, 0 }).Updated == null, "invalid encoding");
            var bad = Path.Combine(baseDir, "bad.zip");
            Reject(() => p.Pack.AscSource(bad, p.Trace), "1.20 FMM ZIP");
            Reject(() => Payload.Library(bad, Payload.Ref, p.Trace), "非法文件名");
            Reject(() => Payload.Library(Path.Combine(baseDir, "duplicates.zip"), Payload.D2D, p.Trace),
                   "仅含一个");
            Reject(() => Payload.Library(Path.Combine(p.Root, Guard.GameExe), Payload.D2D, p.Trace), "不符");
            Check(!Guard.IsNative(Path.Combine(p.Root, Guard.GameExe), true), "exe is not DLL");
            Check(!Guard.IsNative(bad, false), "non-PE");
            var package = Preview(p, Mode.Scan);
            Check(package.Missing == 281 && package.AscMatches == 0 && package.Dependencies == 0 &&
                      !package.CanRun,
                  "empty");
            Check(!Preview(p, Mode.Recover).CanRun, "nothing to recover");
            Check(!Preview(p, Mode.Uninstall, false, true).CanRun, "no known entry");
            Check(Preview(p, Mode.Install).Changes.Count == 281 && !p.Pending && !File.Exists(p.Index), "dry run");
            var conflict = Guard.Under(p.Root, "reframework/autorun/wb14_wp10_duplicate.lua");
            ChangeFile(conflict, new byte[] { 1 });
            var blocked = Preview(p, Mode.Install);
            Check(blocked.Conflicts == 1 && !blocked.CanRun && File.ReadAllBytes(conflict)[0] == 1,
                  "duplicate loader");
            ChangeFile(conflict, null);
            Put(p, Payload.Ref, "private");
            Put(p, Payload.D2D, "private");
            Put(p, "hid.dll", "unknown");
            var variant = Plan.Build(p, new Options { Mode = Mode.Dependencies, Asc = bad, Ref = bad, D2D = bad });
            Check(variant.Blocks.Count > 0 && variant.Changes.Count == 0, "do not mix third-party files");
            Verify(p, Payload.Ref, "private");
            Verify(p, Payload.D2D, "private");
            Put(p, Payload.Ref, null);
            Put(p, Payload.D2D, null);
            Put(p, "hid.dll", null);
            Put(p, Payload.Config, key + "=true\n" + key + "=false\n");
            Check(!Plan.Build(p, new Options { Mode = Mode.Dependencies, EnableLoader = true }).CanRun,
                  "ambiguous loader");
            Put(p, Payload.Config, null);
            var ok = Preview(p, Mode.Install);
            Put(p, Payload.Config, "changed");
            Reject(() => Apply(ok), "预览后");
            Check(!p.Pending && !File.Exists(p.Index) && !File.Exists(p.Destination(Payload.Main)),
                  "stale preview no writes");
            Put(p, Payload.Config, null);
            bool caught = false;
            string locked = Path.Combine(p.Root, Guard.GameExe);
            using (var file = File.Open(locked, FileMode.Open, FileAccess.Read, FileShare.None))
            {
                try
                {
                    Guard.ValidateGame(p.Root);
                }
                catch (IOException e)
                {
                    p.Trace.Error("fixture lock", e);
                    caught = true;
                }
            }
            Check(caught, "locked file");
            var exported = Path.Combine(baseDir, "diagnostics.log");
            p.Trace.Export(exported);
            var all = File.ReadAllText(exported);
            Check(all == p.Trace.All && all.Contains("System.IO.IOException") && all.Contains("fixture lock") &&
                      all.Contains("Guard.IsNative") && all.Contains(Payload.Main) && all.Contains("SHA-256"),
                  "full log");
            Reject(() => p.Trace.Export(exported), "已经存在");
            Reject(() => p.Trace.Export(Path.Combine(baseDir, "bad.exe")), ".log");
            Check(Directory.GetFiles(p.Root, "*", SearchOption.AllDirectories).Length == 2, "dry run isolated");
        }
        static void Partial(Profile p)
        {
            var first = Preview(p, Mode.Install);
            Check(first.Missing == 1 && first.Different == 1 && first.Matches == 279 && !first.CanRun,
                  "no implicit replacement");
            Verify(p, Payload.Engine, "previous");
            Verify(p, Payload.Main, null);
            var approved = Preview(p, Mode.Install, true);
            Check(approved.Changes.Count == 2 && approved.Changes[1].Path == Payload.Main, "engine before entry");
            Transaction.Fault = (step, i) =>
            {
                if (step == "after" && i == 0) throw new IOException("stop after engine");
            };
            Reject(() => Apply(approved), "已撤回");
            Verify(p, Payload.Engine, "previous");
            Verify(p, Payload.Main, null);
            Check(!p.Pending && !File.Exists(p.Index), "first rollback");
            Transaction.Fault = (step, i) =>
            {
                if (step == "after" && i == 2) throw new IOException("stop after index");
            };
            Reject(() => Apply(approved), "已撤回");
            Check(!p.Pending && !File.Exists(p.Index), "rollback after receipt");
            Verify(p, Payload.Engine, "previous");
            Verify(p, Payload.Main, null);
            int locked = 0;
            Transaction.Fault = (step, i) =>
            {
                if (step != "replace") return;
                locked++;
                throw new IOException("locked", unchecked((int)0x80070020));
            };
            Reject(() => Apply(approved), "已撤回");
            Check(locked == 4 && !p.Pending && !File.Exists(p.Index), "retry limit and rollback");
            Verify(p, Payload.Engine, "previous");
            Transaction.Fault = (step, i) =>
            {
                if (step != "replace") return;
                if (i == 0) throw new IOException("temporarily busy", unchecked((int)0x80070497));
                locked++;
            };
            Apply(approved);
            Transaction.Fault = null;
            Check(locked == 5, "temporary replace error recovered");
            Check(Preview(p, Mode.Scan).Matches == 281, "successful repair");
            Check(p.Ownership(Guard.Digest(p.Index)).Count == 2, "own only repaired files");
            Check(!Preview(p, Mode.Install).CanRun, "idempotent");
            var backup = p.BackupPath(Guard.Hash("previous"));
            Check(File.ReadAllText(backup) == "previous", "backed up old engine");
            ChangeFile(backup, new byte[] { 1 });
            Reject(() => Preview(p, Mode.Uninstall), "备份校验失败");
            ChangeFile(backup, Guard.Utf8.GetBytes("previous"));
            Put(p, Payload.Main, "edited");
            Check(!Preview(p, Mode.Uninstall).CanRun, "never break a modified pair");
            Verify(p, Payload.Main, "edited");
            Restore(p, Payload.Main);
            var bytes = File.ReadAllBytes(p.Index);
            ChangeFile(p.Index, new byte[] { 1, 2, 3 });
            bool corrupt = false;
            try
            {
                Preview(p, Mode.Uninstall);
            }
            catch (System.Security.Cryptography.CryptographicException)
            {
                corrupt = true;
            }
            Check(corrupt, "damaged state must fail closed");
            ChangeFile(p.Index, bytes);
            var remove = Preview(p, Mode.Uninstall);
            Check(remove.Changes.Count == 2 && remove.Kept == 279 && remove.Changes[0].Path == Payload.Main,
                  "selective uninstall");
            Transaction.Fault = (step, i) =>
            {
                if (step == "after" && i == 2) throw new IOException("stop uninstall");
            };
            Reject(() => Apply(remove), "已撤回");
            Transaction.Fault = null;
            Check(Preview(p, Mode.Scan).Matches == 281 && File.ReadAllBytes(p.Index).SequenceEqual(bytes),
                  "restore pinned data and receipt");
            Apply(remove);
            Check(!p.Pending && !File.Exists(p.Index), "uninstalled");
            Verify(p, Payload.Engine, "previous");
            Verify(p, Payload.Main, null);
            Restore(p, Payload.Main);
            Restore(p, Payload.Engine);
            Check(!Preview(p, Mode.Uninstall).CanRun, "manual install opt-in only");
            var one = p.Pack.Files.Keys.First(k => k.StartsWith("natives/"));
            Put(p, one, "retain");
            var shared = Preview(p, Mode.Uninstall, false, true);
            Check(shared.CanRun && shared.Changes.Count == 280 && shared.Kept == 1 &&
                      !shared.Changes.Any(x => x.Path == one),
                  "manual exact matches only");
            Verify(p, one, "retain");
            ChangeFile(p.Index, p.Protect("bad\t-"));
            Reject(() => Preview(p, Mode.Scan), "安装记录");
        }
        static void Conflict(Profile p)
        {
            Transaction.Fault = (s, i) =>
            {
                if (s == "after" && i == 0)
                {
                    Put(p, Payload.Engine, "foreign");
                    throw new IOException("interrupted after edit");
                }
            };
            Reject(() => Apply(Preview(p, Mode.Install, true)), "操作中断");
            Transaction.Fault = null;
            Check(p.Pending && !Preview(p, Mode.Install, true).CanRun, "pending prevents a new install");
            Reject(() => Preview(p, Mode.Recover), "中断后文件被修改");
            Verify(p, Payload.Engine, "foreign");
            Restore(p, Payload.Engine);
            var safe = Preview(p, Mode.Recover);
            Check(safe.CanRun, "recovery after resolving conflict");
            Apply(safe);
            Verify(p, Payload.Engine, "previous");
            Verify(p, Payload.Main, null);
            Check(!p.Pending, "cleared after verified restore");
        }
        static void Full(Profile p, string[] args)
        {
            Check(args.Length == 0 || args.Length == 3, "dependency inputs");
            const string cfg = "custom=1\r\nLooseFileLoader_Enabled=false  # keep\r\n";
            Put(p, Payload.Config, cfg);
            var add = new Options { Mode = Mode.Install, EnableLoader = true };
            if (args.Length == 3)
            {
                add.Asc = args[0];
                add.Ref = args[1];
                add.D2D = args[2];
            }
            var install = Plan.Build(p, add);
            Check(install.CanRun && install.Changes.Count == (args.Length == 3 ? 318 : 282), "full plan");
            Apply(install);
            var scan = Preview(p, Mode.Scan);
            Check(scan.Matches == 281 && scan.Managed == 281 && scan.Dependencies == (args.Length == 3 ? 2 : 1) &&
                      scan.AscMatches == (args.Length == 3 ? 34 : 0) && !scan.OptionalWarning,
                  "full scan");
            Check(!Plan.Build(p, add).CanRun, "repeat full install");
            Check(!File.Exists(Guard.Under(p.Root, "modinfo.ini")) && !p.Pending, "no manager files");
            Verify(p, Payload.Config, cfg.Replace("false", "true"));
            Check(Guard.Digest(p.BackupPath(Guard.Hash(cfg))) == Guard.Hash(cfg), "loader backup");
            if (args.Length == 3)
            {
                Put(p, Payload.D2D, null);
                var deps = Plan.Build(p, new Options { Mode = Mode.Dependencies, D2D = args[2] });
                Check(deps.Changes.Count == 1 && deps.Changes.First().Path == Payload.D2D, "dependencies only");
                Apply(deps);
                Check(Preview(p, Mode.Scan).Dependencies == 2, "fully repaired");
            }
            string asset = p.Pack.Files.Keys.First(k => k.StartsWith("natives/"));
            Put(p, asset, "user edit");
            var remove = Preview(p, Mode.Uninstall);
            Check(remove.CanRun && remove.Kept == 1 && remove.Changes.Count == 280, "preserve user asset");
            Apply(remove);
            Verify(p, asset, "user edit");
            Verify(p, Payload.Config, cfg.Replace("false", "true"));
            Check(Preview(p, Mode.Scan).Dependencies == scan.Dependencies, "shared files remain");
            Check(!Preview(p, Mode.Uninstall).CanRun, "uninstall repeat no harm");
            Restore(p, asset);
            Apply(Preview(p, Mode.Uninstall));
            var final = Preview(p, Mode.Scan);
            Check(final.Managed == 0 && final.Missing == 281 && !File.Exists(p.Index) && !p.Pending,
                  "finish clean");
        }
        static void Upgrade(Profile p, string home, bool dependencies)
        {
            var old = Preview(p, Mode.Scan);
            Check(old.Matches == 242 && old.Different == 3 && old.Missing == 36, "verified HUD02 input");
            Check(old.Dependencies == (dependencies ? 2 : 0), "prerequisites before");
            var program = Console.Out;
            var output = new StringWriter();
            try
            {
                Console.SetOut(output);
                // All targets come from the fixture, never the local Steam library.
                string game = "\"" + Path.Combine(p.Root, Guard.GameExe) + "\"";
                Check(Program.Command(new[] { "install", "--game", game, "--apply" }, home, p.Trace, p.Pack) == 3,
                      "blocked upgrade");
                Check(Program.Command(new[] { "repair", "--game", game, "--replace" }, home, p.Trace, p.Pack) == 0,
                      "preview");
                Check(!File.Exists(p.Index) && Preview(p, Mode.Scan).Matches == 242, "no automatic changes");
                Check(Program.Command(new[] { "repair", "--game", game, "--replace", "--apply" }, home, p.Trace,
                                      p.Pack) == (dependencies ? 0 : 2),
                      "authorized upgrade");
                var upgraded = Preview(p, Mode.Scan);
                Check(upgraded.Matches == 281 && upgraded.Managed == 39 &&
                          upgraded.Dependencies == old.Dependencies,
                      "two scripts, a font and 36 private assets");
                Check(Program.Command(new[] { "uninstall", "--game", p.Root, "--apply" }, home, p.Trace, p.Pack) ==
                          2,
                      "keep manual files");
                Check(!p.Pending && !File.Exists(p.Index) && Preview(p, Mode.Scan).Matches == 242,
                      "restore HUD02");
                Check(output.ToString().Contains("仅预览") && output.ToString().Contains(Payload.Engine),
                      "console details");
            }
            finally
            {
                Console.SetOut(program);
                output.Dispose();
            }
        }
        static void PriorPlayer(Profile p, string mode)
        {
            bool previous = mode == "previous" || mode == "hotfix9" || mode == "hotfix10";
            int count = previous ? 2 : 39;
            string original = Guard.Digest(p.Destination(Payload.Main));
            var before = Preview(p, Mode.Install);
            Check(before.Matches == 281-count && before.Different == (previous ? 2 : 3) &&
                  before.Missing == (previous ? 0 : 36) && !before.CanRun, "explicit upgrade");
            if (previous)
            {
                string number = mode == "previous" ? "8" : mode == "hotfix9" ? "9" : "10";
                string label = "rc.6-hotfix." + number;
                Check(before.Results.Any(x => x.Name == Payload.Main && x.Status == label), "paired upgrade");
                var engine = File.ReadAllBytes(p.Destination(Payload.Engine));
                Restore(p, Payload.Engine);
                var mixed = Preview(p, Mode.Install);
                Check(!mixed.CanRun && mixed.Results.Any(x => x.Name == Payload.Main && x.Status == "内容不同"),
                      "never label a partial upgrade as an intact pair");
                ChangeFile(p.Destination(Payload.Engine), engine);
            }
            else
            {
                string label = mode == "rc3" ? "初版 rc.3" : "rc.3 修复版";
                Check(before.Results.Any(x => x.Name == Payload.Main && x.Status == label), "old entry");
                Check(original == (mode == "rc3" ? Payload.InitialMainSha : Payload.P0MainSha), "old SHA");
            }
            var fix = Preview(p, Mode.Install, true);
            Check(fix.Changes.Count == count && fix.Changes.Last().Path == Payload.Main &&
                  fix.Changes.Last().Before == original && fix.Changes[count-2].Path == Payload.Engine,
                  "upgrade engine before entry");
            Transaction.Fault = (step, i) =>
            {
                if (step == "after" && i == count-1) throw new IOException("interrupted upgrade");
            };
            Reject(() => Apply(fix), "已撤回");
            Transaction.Fault = null;
            Check(!p.Pending && Guard.Digest(p.Destination(Payload.Main)) == original &&
                  Preview(p, Mode.Scan).Missing == before.Missing, "old files intact");
            Apply(fix);
            var scan = Preview(p, Mode.Scan);
            Check(scan.Matches == 281 && scan.Managed == count && !Preview(p, Mode.Install).CanRun,
                  "upgrade ownership");
            Check(!Preview(p, Mode.Uninstall, false, true).CanRun, "do not separate shared files on restore");
            var undo = Preview(p, Mode.Uninstall);
            Check(undo.Changes.Count == count && undo.Kept == 281-count, "leave hand-installed files alone");
            Apply(undo);
            Check(!p.Pending && Guard.Digest(p.Destination(Payload.Main)) == original, "manual rollback");
        }

        static void ManagedUpgrade(Profile p)
        {
            // Model a full assistant installation on an originally empty directory.
            string owners = String.Join("\n", p.Pack.Files.Keys.OrderBy(k => k, StringComparer.Ordinal)
                                        .Select(k => k + "\t" + Guard.Missing));
            ChangeFile(p.Index, p.Protect(owners));
            string originalRecord = Guard.Digest(p.Index);
            var upgrade = Preview(p, Mode.Install, true);
            Check(upgrade.Managed == 281 && upgrade.Changes.Count == 2 &&
                  upgrade.Changes[0].Path == Payload.Engine && upgrade.Changes[1].Path == Payload.Main,
                  "only update two managed scripts");
            Apply(upgrade);
            Check(Guard.Digest(p.Index) == originalRecord && Preview(p, Mode.Scan).Matches == 281,
                  "retain original installation record across updates");
            var uninstall = Preview(p, Mode.Uninstall);
            Check(uninstall.Changes.Count == 281, "uninstall the entire managed installation");
            Apply(uninstall);
            var scan = Preview(p, Mode.Scan);
            Check(scan.Missing == 281 && scan.Managed == 0 && !p.Pending, "no stranded release files");
        }

        static void Independent(Profile p, string[] args)
        {
            // Only the loader and framework are required. Neither optional component is selected.
            Apply(Plan.Build(p, new Options { Mode = Mode.Install, Ref = args[1], EnableLoader = true }));
            var bare = Preview(p, Mode.Scan);
            Check(bare.Matches == 281 && bare.Dependencies == 2 && bare.AscMatches == 0 &&
                  bare.Problems == 0 && !bare.OptionalWarning, "standalone without Long Sword or D2D");
            Verify(p, Payload.D2D, null);
            foreach (var key in p.Pack.Asc.Keys) Verify(p, key, null);
            Put(p, "hid.dll", "different shared library");
            Check(Preview(p, Mode.Scan).Problems == 0, "shared library does not imply a provider");
            var selected = new Options { Mode = Mode.Dependencies, Asc = args[0] };
            Check(!Plan.Build(p, selected).CanRun, "no mixed shared libraries");
            Put(p, "hid.dll", null);
            string config = "reframework/data/UserDataExtension/AscendanceLongSword/20_pad.json";
            Put(p, config, "personal");
            var changed = Plan.Build(p, selected);
            Check(changed.OptionalWarning && changed.Blocks.Count > 0 && !changed.CanRun,
                  "report and protect partial provider with edited config");
            Verify(p, config, "personal");
            Put(p, config, null);
            Apply(Plan.Build(p, selected));
            Check(Preview(p, Mode.Scan).AscMatches == 34, "opt in to exact FMM");
            Put(p, config, null);
            var partial = Plan.Build(p, selected);
            Check(partial.OptionalWarning && partial.Changes.Count == 1 && partial.Changes[0].Path == config,
                  "only fill missing provider file");
            Apply(partial);
            Check(Preview(p, Mode.Scan).Problems == 0, "completed provider");
            Put(p, config, "personal");
            Check(Preview(p, Mode.Scan).OptionalWarning && !Plan.Build(p, selected).CanRun,
                  "never replace custom settings");
            Verify(p, config, "personal");
        }

        static void Framework(Profile p, string home, string[] args)
        {
            const string old = "b47842c471fc6f821dd38a1447864b7bedab3881";
            const string first = "d7d59ad162ad6e3900859d3a7b6773dbf60001aa";
            const string newer = "c79beac7c6e7cc9b12c4931006fba33d731a5adf";
            const string prefix = "[2026-12-18 10:15:00.012] [REFramework] [info] Commit hash: ";
            Check(RefBuilds.BeforeFix(old) && !RefBuilds.BeforeFix(first), "01427 vs 01428");
            Check(RefBuilds.Label(old).Contains("01427") && RefBuilds.Label(newer).Contains("01473"),
                  "tag mapping");
            Check(RefBuilds.ParseRevision("\ufeff" + old.ToUpperInvariant() + "\r\n") == old &&
                      RefBuilds.ParseRevision(old + "0") == null,
                  "revision validation");
            Check(RefBuilds.LastRun("Commit hash: " + old) == null &&
                      RefBuilds.LastRun(new string('\n', 20) + prefix + old) == null,
                  "reject unrelated log text");
            Check(RefBuilds.Embedded(Guard.Utf8.GetBytes(old + "\n" + first)) == null, "ambiguous revisions");
            Check(RefBuilds.Embedded(Guard.Utf8.GetBytes(old + "1")) == null, "bounded tokens");
            var rev = Guard.Under(p.Root, RefBuilds.RevisionFile);
            var log = Guard.Under(p.Root, RefBuilds.LogFile);
            ChangeFile(rev, Guard.Utf8.GetBytes(newer + "\r\n"));
            ChangeFile(log, Guard.Utf8.GetBytes(prefix + old + "\r\nsensitive fixture line"));
            var missing = Preview(p, Mode.Scan);
            Check(missing.Dependencies == 0 && missing.RefDescription.Contains("缺失") && missing.VersionWarning,
                  "neither a log nor manifest can prove a DLL exists");
            var bytes = File.ReadAllBytes(Guard.Under(p.Root, Guard.GameExe));
            bytes[151] = 0x20;
            var dll = p.Destination(Payload.Ref);
            ChangeFile(dll, bytes.Concat(Guard.Utf8.GetBytes(old)).ToArray());
            var stale = Preview(p, Mode.Scan);
            Check(stale.Dependencies == 0 && stale.RefDescription.Contains("01427") &&
                      stale.RefDescription.Contains("版本较旧") && stale.VersionWarning,
                  "old embedded revision");
            Reject(() => Payload.Library(dll, Payload.Ref, p.Trace), "不符");
            ChangeFile(dll, bytes.Concat(Guard.Utf8.GetBytes(newer)).ToArray());
            var forged = Preview(p, Mode.Scan);
            Check(forged.Dependencies == 0 && forged.RefDescription.Contains("01473") &&
                      forged.RefDescription.Contains("未核验") && forged.VersionWarning,
                  "metadata cannot spoof digest");
            Reject(() => Payload.Library(dll, Payload.Ref, p.Trace), "不符");
            ChangeFile(dll, bytes);
            ChangeFile(rev, Guard.Utf8.GetBytes("not a revision"));
            ChangeFile(log, Guard.Utf8.GetBytes("unrelated text"));
            var unknown = Preview(p, Mode.Scan);
            Check(unknown.Dependencies == 0 && unknown.RefDescription.Contains("未核验") &&
                      !unknown.RefDescription.Contains("01473"),
                  "unknown native DLL");
            Check(!p.Trace.All.Contains("sensitive fixture line"), "do not export raw game log");
            if (args.Length != 3) return;
            Reject(() => Payload.Library(Path.Combine(home, "mixed.zip"), Payload.Ref, p.Trace),
                   "版本与 DLL 不一致");
            var approved = Payload.Library(args[1], Payload.Ref, p.Trace);
            var kept = Plan.Build(p, new Options { Mode = Mode.Dependencies, Ref = args[1] });
            Check(!kept.CanRun && File.ReadAllBytes(dll).SequenceEqual(bytes), "never overwrite an existing DLL");
            ChangeFile(dll, approved);
            var hash = Guard.Hash(approved);
            var actual = RefBuilds.Trusted[hash];
            Check(RefBuilds.Embedded(approved) == actual, "verified DLL revision marker");
            ChangeFile(rev, Guard.Utf8.GetBytes(actual));
            ChangeFile(log, Guard.Utf8.GetBytes(prefix + old + "\r\n"));
            var conflict = Preview(p, Mode.Scan);
            Check(conflict.VersionWarning && conflict.Dependencies == 1 &&
                      conflict.RefDescription.Contains(RefBuilds.Label(actual)) &&
                      conflict.Results.Any(x => x.Name == "REF 上次运行" && x.Status == "记录不同"),
                  "DLL before stale log");
            ChangeFile(log, Guard.Utf8.GetBytes(prefix + actual + "\r\n"));
            var consistent = Preview(p, Mode.Scan);
            Check(!consistent.VersionWarning && consistent.Dependencies == 1 &&
                      consistent.RefDescription.Contains("已核验"),
                  "all three identities match");
            Check(Guard.Digest(dll) == hash, "read-only framework checks");
        }

        static void Run(Profile p, string mode, string[] args)
        {
            var home = Path.GetDirectoryName(Path.GetDirectoryName(p.Dir));
            switch (mode)
            {
            case "independent":
                Independent(p, args);
                break;
            case "managed9":
                ManagedUpgrade(p);
                break;
            case "rc3":
            case "p0":
            case "previous":
            case "hotfix9":
            case "hotfix10":
                PriorPlayer(p, mode);
                break;
            case "framework":
                Framework(p, home, args);
                break;
            case "core":
                Core(p, home);
                break;
            case "partial":
                Partial(p);
                break;
            case "conflict":
                Conflict(p);
                break;
            case "full":
                Full(p, args);
                break;
            case "prepare":
                Apply(Plan.Build(p, new Options { Mode = Mode.Dependencies, EnableLoader = true, Asc = args[0],
                                                  Ref = args[1], D2D = args[2] }));
                Check(Preview(p, Mode.Scan).Dependencies == 2, "isolated local dependencies");
                break;
            case "hud02":
                Upgrade(p, home, args.Length == 3);
                break;
            case "junction":
                Reject(() => Preview(p, Mode.Install), "目录联接");
                break;
            case "crash":
                Transaction.Fault = (s, i) =>
                {
                    if (s == "after" && i == 1) Environment.Exit(73);
                };
                Apply(Preview(p, Mode.Install, true));
                throw new Exception("expected exit");
            case "recover":
                Check(p.Pending && Preview(p, Mode.Scan).Pending && !Preview(p, Mode.Uninstall).CanRun,
                      "new process sees journal");
                Apply(Preview(p, Mode.Recover));
                Verify(p, Payload.Engine, "previous");
                Verify(p, Payload.Main, null);
                Check(!p.Pending && !File.Exists(p.Index), "recovered after process exit");
                break;
            default:
                throw new ArgumentException(mode);
            }
        }
    }
}
