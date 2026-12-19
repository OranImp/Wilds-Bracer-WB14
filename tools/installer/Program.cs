using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Windows.Forms;

[assembly:AssemblyTitle("WB14 安装与卸载助手")]
[assembly:AssemblyProduct("Wilds Bracer WB14")]
[assembly:AssemblyCompany("WB14 contributors")]
[assembly:AssemblyVersion(WB14.Setup.Payload.SetupVersion + ".0")]
[assembly:AssemblyFileVersion(WB14.Setup.Payload.SetupVersion + ".0")]
[assembly:AssemblyInformationalVersion(WB14.Setup.Payload.SetupVersion + "+player." + WB14.Setup.Payload.Version)]

namespace WB14.Setup
{
    internal static class Program
    {
        internal static readonly Action<int, int, string> Silent = (i, t, s) =>
        {};
        private static void Crash(Log log, Exception error, bool gui)
        {
            if (log != null) log.Error("助手异常", error);
            string info =
                error.Message + Environment.NewLine + "详细日志  " +
                (log == null || log.FileName == null ? "无法写入日志目录，请检查权限和剩余空间。" : log.FileName);
            if (gui)
                MessageBox.Show(info, "WB14 安装助手", MessageBoxButtons.OK, MessageBoxIcon.Error);
            else
                Console.Error.WriteLine(info);
        }
        [STAThread]
        private static int Main(string[] args)
        {
            bool gui = args.Length == 0;
            Log log = null;
            try
            {
                var home = Log.Home;
                log = new Log(home);
                var pack = new Payload();
                log.Write("内置玩家包已核验 SHA-256 " + Payload.PlayerSha);
                if (!gui)
                {
                    Console.SetOut(
                        new StreamWriter(Console.OpenStandardOutput(), Guard.Utf8) { AutoFlush = true });
                    Console.SetError(
                        new StreamWriter(Console.OpenStandardError(), Guard.Utf8) { AutoFlush = true });
                    return Command(args, home, log, pack);
                }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
                Application.ThreadException += (s, e) => Crash(log, e.Exception, true);
                using (var window = new MainWindow(home, log, pack)) Application.Run(window);
                return 0;
            }
            catch (Exception ex)
            {
                Crash(log, ex, gui);
                return 1;
            }
            finally
            {
                if (log != null) log.Dispose();
            }
        }
        internal const string Help = "WB14 Setup " + Payload.SetupVersion + "   ·   " + Payload.Version + @"
  scan | install | repair | deps | uninstall | recover
  --game <绝对路径>          手动输入游戏文件夹或 MonsterHunterWilds.exe
  --asc <1.20 FMM ZIP>       补齐可选太刀缺失文件
  --ref <DLL 或 ZIP>         补齐 REFramework
  --d2d <DLL 或 ZIP>         补齐 D2D
  --loader                   启用松散文件加载
  --replace                  允许备份并替换不同的 WB14 文件
  --include-existing         卸载时包括手动安装的同版本文件
  --apply                    执行选定操作，省略时仅预览";
        internal static int Command(string[] args, string home, Log log, Payload pack)
        {
            if (args.Length == 0 || args[0] == "--help" || args[0] == "/?")
            {
                Console.WriteLine(Help);
                return 0;
            }
            string root = null;
            var o = new Options();
            bool apply = false;
            switch (args[0].ToLowerInvariant())
            {
            case "scan":
                o.Mode = Mode.Scan;
                break;
            case "install":
            case "repair":
                o.Mode = Mode.Install;
                break;
            case "deps":
                o.Mode = Mode.Dependencies;
                break;
            case "uninstall":
                o.Mode = Mode.Uninstall;
                break;
            case "recover":
                o.Mode = Mode.Recover;
                break;
            default:
                throw new ArgumentException(Help);
            }
            var flags = new HashSet<string>(Guard.IgnoreCase);
            for (int i = 1; i < args.Length; i++)
            {
                string k = args[i].ToLowerInvariant();
                Guard.Require(flags.Add(k), "重复选项 " + k);
                switch (k)
                {
                case "--game":
                    root = Value(args, ref i);
                    break;
                case "--asc":
                    o.Asc = Value(args, ref i);
                    break;
                case "--ref":
                    o.Ref = Value(args, ref i);
                    break;
                case "--d2d":
                    o.D2D = Value(args, ref i);
                    break;
                case "--loader":
                    o.EnableLoader = true;
                    break;
                case "--replace":
                    o.Replace = true;
                    break;
                case "--include-existing":
                    o.IncludeExisting = true;
                    break;
                case "--apply":
                    apply = true;
                    break;
                default:
                    throw new ArgumentException("未知选项 " + k);
                }
            }
            Guard.Require(!apply || o.Mode != Mode.Scan, "扫描为只读操作。");
            Guard.Require(!o.IncludeExisting || o.Mode == Mode.Uninstall, "--include-existing 仅用于卸载。");
            Guard.Require(!o.Replace || o.Mode == Mode.Install, "--replace 仅用于安装或修复。");
            Guard.Require(o.Mode == Mode.Install || o.Mode == Mode.Dependencies ||
                              (o.Asc == null && o.Ref == null && o.D2D == null && !o.EnableLoader),
                          "前置选项仅用于 install / repair / deps。");
            if (root == null)
            {
                var found = Steam.Find(log);
                Guard.Require(found.Count == 1, "无法唯一确定正式版游戏位置，请用 --game 指定目录。");
                root = found[0];
            }
            log.Write("命令行 " + o.Mode + "  执行 " + apply + "  目录 " + root);
            var profile = new Profile(root, home, pack, log);
            var plan = Plan.Build(profile, o);
            Console.WriteLine("日志 " + log.FileName);
            Console.WriteLine(plan.Summary);
            if (o.Mode == Mode.Scan)
            {
                foreach (var row in plan.Results.Where(x => x.Level != Level.Good || x.Area == "前置" ||
                                                            x.Area == "环境"))
                    Console.WriteLine(row.Area + "  " + row.Status + "  " + row.Name + "  " + row.Hint);
                return plan.Problems == 0 ? 0 : 2;
            }
            Console.WriteLine(plan.Description());
            if (plan.Blocks.Count > 0) return 3;
            if (!apply)
            {
                Console.WriteLine("仅预览，游戏目录未更改。");
                return 0;
            }
            if (plan.CanRun) Transaction.Apply(plan, Silent);
            var check = Plan.Build(profile, new Options());
            Console.WriteLine("复核 " + check.Summary);
            if (check.RefDescription != null) Console.WriteLine(check.RefDescription);
            if (o.Mode == Mode.Recover) return check.Pending ? 3 : 0;
            if (o.Mode == Mode.Uninstall) return plan.Kept > 0 ? 2 : 0;
            if (o.Mode == Mode.Dependencies) return check.Dependencies == 2 && !check.VersionWarning && !check.OptionalWarning ? 0 : 2;
            return check.Problems == 0 ? 0 : 2;
        }
        private static string Value(string[] args, ref int i)
        {
            Guard.Require(i + 1 < args.Length && !args[i + 1].StartsWith("--") &&
                              !String.IsNullOrWhiteSpace(args[i + 1]),
                          "缺少选项的路径参数。");
            return Guard.Clean(args[++i]);
        }
    }
}
