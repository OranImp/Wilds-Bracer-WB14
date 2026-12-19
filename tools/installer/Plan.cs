using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace WB14.Setup
{
    internal enum Mode
    {
        Scan,
        Install,
        Dependencies,
        Uninstall,
        Recover
    }
    internal class Options
    {
        internal Mode Mode;
        internal bool Replace, IncludeExisting, EnableLoader;
        internal string Asc, Ref, D2D;
        internal Options Snapshot() { return (Options) MemberwiseClone(); }
    }
    internal enum Level
    {
        Good,
        Info,
        Warning,
        Problem
    }
    internal sealed class Result
    {
        internal string Area, Status, Name, Hint;
        internal Level Level;
    }
    internal sealed partial class Plan
    {
        internal Profile Context;
        internal Options Options;
        internal string OwnerPath
        {
            get {
                return Context.Index;
            }
        }
        internal string StateHash, JournalHash, OldOwners, NewOwners, Fingerprint;
        internal readonly List<Change> Changes = new List<Change>();
        internal readonly List<Result> Results = new List<Result>();
        internal readonly List<string> Blocks = new List<string>();
        internal readonly List<string> Notes = new List<string>();
        internal int Matches, Missing, Different, Managed, AscMatches, Dependencies, Conflicts, Kept;
        internal bool Running, Pending, OptionalWarning;
        internal bool CanRun
        {
            get {
                return Options.Mode != Mode.Scan && Blocks.Count == 0 &&
                       (Changes.Count > 0 || NewOwners != OldOwners);
            }
        }
        internal int Problems
        {
            get {
                return Results.Count(r => r.Level == Level.Warning || r.Level == Level.Problem);
            }
        }
        private readonly Dictionary<string, string> seen = new Dictionary<string, string>(Guard.IgnoreCase);
        private readonly StringBuilder fingerprint = new StringBuilder();
        private SortedDictionary<string, string> owners;
        private Payload Pack
        {
            get {
                return Context.Pack;
            }
        }
        private Log Trace
        {
            get {
                return Context.Trace;
            }
        }
        internal string Summary
        {
            get {
                return "玩家文件 " + Matches + "/" + Pack.Files.Count + "    缺失 " + Missing +
                       "    不同 " + Different + "    必需前置 " + Dependencies + "/2    冲突 " + Conflicts;
            }
        }
        internal string Title
        {
            get {
                if (Pending) return "上次操作未完成";
                if (Conflicts > 0) return "发现重复入口";
                if (Missing == Pack.Files.Count) return "尚未安装 WB14";
                if (Matches != Pack.Files.Count) return "玩家文件需要检查";
                if (Dependencies != 2) return "玩家包完整，请检查前置";
                if (VersionWarning) return "文件完整，请核对框架版本记录";
                if (OptionalWarning) return "底座完整，请核对可选组件";
                return "全部文件核验通过";
            }
        }
        internal static Plan Build(Profile p, Options options)
        {
            var plan = new Plan { Context = p, Options = options.Snapshot() };
            plan.Run();
            return plan;
        }
        private void Add(string area, string name, string status, Level level, string hint)
        {
            var r = new Result { Area = area, Name = name, Status = status, Level = level, Hint = hint };
            Results.Add(r);
            Trace.Write("检查 " + area + " | " + status + " | " + name + " | " + hint);
        }
        private string Observe(string key, string expected)
        {
            string h = Guard.Digest(Context.Destination(key));
            seen.Add(key, h);
            Trace.Write("SHA-256 " + key + "  实际 " + h + "  预期 " + expected);
            fingerprint.AppendLine(key + "\t" + h);
            return h;
        }
        private void Block(string message)
        {
            if (!Blocks.Contains(message)) Blocks.Add(message);
        }
        private void Schedule(string key, byte[] data, string reason)
        {
            string after = data == null ? Guard.Missing : Guard.Hash(data);
            if (seen[key] != after) Changes.Add(new Change(key, seen[key], after, reason, data));
        }
        private void Run()
        {
            Trace.Write("操作 " + Options.Mode + "  目录 " + Context.Root);
            fingerprint.AppendLine(Context.Key).AppendLine(Options.Mode.ToString());
            Running = Guard.Running();
            if (Running)
            {
                Add("环境", "MonsterHunterWilds.exe", "运行中", Level.Warning, "请正常退出游戏后重试。");
                Block("游戏正在运行。只能检查，无法写入。");
            }
            JournalHash = Guard.Digest(Context.Journal);
            Pending = JournalHash != Guard.Missing;
            fingerprint.AppendLine(JournalHash);
            if (Pending)
            {
                Add("恢复", "未完成的文件事务", "待撤回", Level.Problem, "请先撤回上次操作，再重新检查。");
                if (Options.Mode == Mode.Recover)
                {
                    string id;
                    var rows = Transaction.InspectRecovery(Context, JournalHash, out id);
                    foreach (var c in rows)
                    {
                        var actual = Guard.Digest(Context.Destination(c.Path));
                        fingerprint.AppendLine(c.Path + "\t" + actual);
                        Changes.Add(
                            new Change(c.Path, actual, c.Before, actual == c.Before ? "核对" : "撤回", null));
                    }
                    Notes.Add("只恢复中断前的版本。已改变且不属于本次事务的文件会阻止撤回。");
                }
                else
                    Block("发现未完成的操作，请先撤回。");
            }
            else if (Options.Mode == Mode.Recover)
                Block("当前没有需要撤回的操作。");
            else
            {
                StateHash = Guard.Digest(OwnerPath);
                fingerprint.AppendLine(StateHash);
                owners = Context.Ownership(StateHash);
                OldOwners = Profile.OwnerText(owners);
                Managed = owners.Count;
                InspectConflicts();
                InspectRequirements();
                Player();
                NewOwners = Profile.OwnerText(owners);
            }
            if (Options.Mode != Mode.Scan && Trace.FileName == null) Block("无法保存操作日志。");
            foreach (var x in Changes)
            {
                fingerprint.AppendLine(x.Record);
                Trace.Write("预览 " + x.Reason + " " + x.Record);
            }
            foreach (var note in Notes)
                Trace.Write("提示 " + note);
            foreach (var b in Blocks)
                Trace.Write("阻止 " + b);
            Fingerprint = Guard.Hash(fingerprint.ToString());
            Trace.Write(Summary + "    已登记 " + Managed + "    计划 " + Changes.Count + "    保留 " + Kept +
                        "    预览编号 " + Fingerprint);
        }
        private void InspectConflicts()
        {
            const string autorun = "reframework/autorun";
            string dir = Guard.Under(Context.Root, autorun);
            if (!Guard.Probe(dir, true)) return;
            foreach (var file in Directory.GetFiles(dir, "*.lua", SearchOption.TopDirectoryOnly)
                         .OrderBy(x => x, StringComparer.Ordinal))
            {
                string name = Path.GetFileName(file);
                if (Guard.IgnoreCase.Equals(name, Path.GetFileName(Payload.Main))) continue;
                if (!Regex.IsMatch(name, @"(?i)^wb14_(?:wp\d\d(?:_|\.|[ (])|l0_|all_weapons_boost)")) continue;
                Conflicts++;
                fingerprint.AppendLine("conflict\t" + name);
                Add("入口", autorun + "/" + name, "可能冲突", Level.Problem,
                    "请先停用独立武器、观察 SDK 或重复的 WB14 入口。");
            }
            if (Conflicts != 0 && (Options.Mode == Mode.Install || Options.IncludeExisting))
                Block("请手动停用冲突入口。助手不会改动其他模组。");
        }
        private void Player()
        {
            // Keep the entry point absent until the engine and assets are ready.
            var order = Pack.Files.Keys.OrderBy(k => k == Payload.Main     ? 2
                                                     : k == Payload.Engine ? 1
                                                                           : 0)
                            .ThenBy(k => k, StringComparer.Ordinal);
            foreach (var key in order)
            {
                string hash = Observe(key, Pack.Files[key]);
                bool absent = hash == Guard.Missing;
                bool same = hash == Pack.Files[key];
                bool initial = key == Payload.Main && hash == Payload.InitialMainSha;
                bool p0 = key == Payload.Main && hash == Payload.P0MainSha;
                string previous = key == Payload.Main ? Payload.PreviousScripts(hash, seen[Payload.Engine]) : null;
                if (same)
                    Matches++;
                else if (absent)
                    Missing++;
                else
                    Different++;
                Add("玩家包", key,
                    same      ? "一致"
                    : absent  ? "缺失"
                    : initial ? "初版 rc.3"
                    : p0      ? "rc.3 修复版"
                              : previous ?? "内容不同",
                    same ? Level.Good : Level.Problem,
                    same      ? (owners.ContainsKey(key) ? "由助手管理" : "已有同版本文件，默认保留")
                    : initial ? "缺少盾斧加载修复。请在修复选项允许备份并替换，再安装。"
                    : p0      ? "旧测试版。升级将替换两份脚本、字体并补齐独立资源。"
                    : previous != null ? "入口和盾斧引擎配套。请在修复选项允许备份并替换两份 Lua，其他差异请逐项核对。"
                    : absent  ? "可从内置玩家包补齐"
                              : "可能是旧版或手动修改。确认后备份再替换。");
                if (Options.Mode != Mode.Install || same) continue;
                if (!absent && !Options.Replace)
                {
                    Block("有内容不同的 WB14 文件。如确需更换，请勾选“备份并替换不同的玩家文件”。");
                    continue;
                }
                if (!owners.ContainsKey(key))
                    owners.Add(key, hash);
                else if (owners[key] != Guard.Missing)
                    Guard.Require(Guard.Digest(Context.BackupPath(owners[key])) == owners[key],
                                  "原始备份不可用，停止修复 " + key);
                Schedule(key, Pack.Data[key], absent ? "补齐玩家文件" : "备份并替换");
            }
            if (Options.Mode == Mode.Install && Dependencies != 2)
                Notes.Add("缺少或未核验的前置见检查结果。安装玩家包并不保证这些前置可用。");
            if (Options.Mode != Mode.Uninstall) return;
            if (Options.IncludeExisting &&
                new[] { Payload.Main, Payload.Engine }.Any(k => owners.ContainsKey(k) &&
                                                                owners[k] != Guard.Missing) &&
                seen.Any(x => Pack.Files.ContainsKey(x.Key) && !owners.ContainsKey(x.Key) &&
                              x.Value == Pack.Files[x.Key]))
                Block(
                    "本次需要还原升级前的脚本。请取消“包括手动安装”，先按原安装记录恢复，避免单独移除配套资源。");
            // A hand-edited entry point must never be left with its paired
            // engine or associated assets removed by this uninstall.
            if (new[] { Payload.Main, Payload.Engine }.Any(k => seen[k] != Guard.Missing &&
                                                                seen[k] != Pack.Files[k]))
                Block("入口或盾斧引擎与此版本不同。请先备份修改，并核对这两份脚本，避免卸载后留下不配对的文件。");
            if (Options.IncludeExisting && seen[Payload.Main] != Pack.Files[Payload.Main] &&
                seen[Payload.Engine] != Pack.Files[Payload.Engine])
                Block("没有找到与此版一致的入口或盾斧引擎，不能移除手动安装的文件。");
            foreach (var key in order.Reverse())
            {
                string was;
                bool managed = owners.TryGetValue(key, out was);
                string hash = seen[key];
                if (!managed)
                {
                    if (hash == Guard.Missing) continue;
                    if (Options.IncludeExisting && hash == Pack.Files[key])
                        Schedule(key, null, "移除手动安装");
                    else
                        Kept++;
                    continue;
                }
                if (hash != Guard.Missing && hash != Pack.Files[key])
                {
                    Kept++;
                    Trace.Write("卸载跳过已改动的文件，保留记录 " + key);
                    continue;
                }
                if (was == Guard.Missing)
                    Schedule(key, null, "移除助手安装");
                else
                    Schedule(key, Context.VerifiedBackup(was), "还原安装前版本");
                owners.Remove(key);
            }
            Notes.Add("共享前置、加载设置、个人配置及存档保持原样。");
            if (Options.IncludeExisting)
                Notes.Add("同时移除同版本的手动安装文件。若由模组管理器安装，建议先在管理器中卸载。");
            if (Kept > 0) Notes.Add("有 " + Kept + " 个已修改或原有文件将保留，请在卸载后复核。");
        }

        private void InspectRequirements()
        {
            bool fix = Options.Mode == Mode.Dependencies || Options.Mode == Mode.Install;
            var wanted = new List<string>();
            var different = new List<string>();
            bool hasProvider = false;
            foreach (var item in Pack.Asc.OrderBy(k => k.Key, StringComparer.Ordinal))
            {
                string h = Observe(item.Key, item.Value);
                // hid.dll and UserDataExtension can be shared by unrelated mods.
                if (h != Guard.Missing && item.Key.IndexOf("AscendanceLongSword", StringComparison.OrdinalIgnoreCase) >= 0)
                    hasProvider = true;
                bool ok = h == item.Value;
                if (ok)
                    AscMatches++;
                else if (h == Guard.Missing)
                    wanted.Add(item.Key);
                else
                    different.Add(item.Key);
            }
            bool complete = AscMatches == Pack.Asc.Count;
            OptionalWarning = hasProvider && !complete;
            Add("前置", "Ascendance Long Sword 1.20（可选）",
                hasProvider ? AscMatches + "/" + Pack.Asc.Count : "未安装",
                complete ? Level.Good : hasProvider ? Level.Warning : Level.Info,
                complete ? "完整 1.20 文件均已核验。"
                         : hasProvider ? "请核对版本与自定义配置，已有文件将保留。"
                                       : "盾斧和操虫棍无需太刀。太刀扩展需要完整 1.20。");
            if (hasProvider)
            {
                foreach (var file in wanted)
                    Add("太刀 1.20", file, "缺失", Level.Warning, "其余文件全部匹配时，可从 1.20 FMM ZIP 补齐。");
                foreach (var file in different)
                    Add("太刀 1.20", file, "内容不同", Level.Warning, "保留现有文件。请核对版本及个人修改。");
            }
            if (fix && !String.IsNullOrEmpty(Options.Asc) && !complete)
            {
                if (different.Count > 0)
                    Block("已有文件与太刀 1.20 不同，请先核对来源与自定义配置，或清空太刀来源只安装底座。");
                else if (wanted.Count > 0)
                {
                    var contents = Pack.AscSource(Options.Asc, Trace);
                    foreach (string item in wanted)
                        Schedule(item, contents[item], "补齐可选太刀 1.20");
                }
            }
            InspectFramework(fix ? Options.Ref : null);
            InspectD2D(fix ? Options.D2D : null);
            string cfg = Observe(Payload.Config, "LooseFileLoader_Enabled=true");
            var raw =
                cfg == Guard.Missing ? null : Guard.ReadAll(Context.Destination(Payload.Config), 1024 * 1024);
            if (raw != null) Guard.Require(cfg == Guard.Hash(raw), "配置在读取时变化，请重新检查。");
            var setting = LoaderSetting.Read(raw);
            if (setting.Enabled) Dependencies++;
            Add("前置", "Loose File Loader", setting.Description, setting.Enabled ? Level.Good : Level.Problem,
                "只检测 re2_fw_config.txt 中的 LooseFileLoader_Enabled。");
            if (fix && Options.EnableLoader && !setting.Enabled)
            {
                if (setting.Updated == null)
                    Block("加载开关格式不明确，请在 REFramework 中手动启用。");
                else
                    Schedule(Payload.Config, setting.Updated, "启用松散文件加载");
            }
            if (fix && Changes.Count > 0)
                Notes.Add("前置只补缺，加载开关按选择修改。卸载 WB14 时保留这些共享项。");
        }
        private void InspectD2D(string source)
        {
            const string key = Payload.D2D, title = "REFramework-D2D（可选）";
            var hash = Observe(key, Payload.D2DHash);
            bool missing = hash == Guard.Missing;
            bool known = Payload.Known(key, hash);
            bool other = !missing && !known && Guard.IsNative(Context.Destination(key), true);
            OptionalWarning |= !missing && !known;
            var level = known ? Level.Good : missing ? Level.Info : Level.Warning;
            string status = known ? "已核验" : missing ? "未安装" : other ? "版本未核验" : "格式异常";
            Add("前置", title, status, level,
                missing ? "用于数字与盾斧覆盖层，可选择本地 DLL 或 ZIP。"
                        : known ? key + "  ·  摘要匹配 " + hash.Substring(0, 12)
                                : "保留现有 DLL，请核对文件 " + key);
            if (String.IsNullOrEmpty(source)) return;
            if (missing)
                Schedule(key, Payload.Library(source, key, Trace), "补齐 " + title);
            else if (!known)
                Notes.Add(title + " 已存在，跳过自动替换。");
        }
        internal string Description()
        {
            var text = new StringBuilder();
            text.AppendLine(Context.Root).AppendLine(Summary).AppendLine();
            if (RefDescription != null) text.AppendLine(RefDescription);
            if (VersionWarning) text.AppendLine("请检查框架版本记录。以当前磁盘 DLL 为准。");
            foreach (var error in Blocks)
                text.AppendLine("无法继续　" + error);
            foreach (var note in Notes)
                text.AppendLine("提示　" + note);
            if (Changes.Count == 0 && OldOwners == NewOwners && Blocks.Count == 0)
                text.AppendLine("当前选择没有需要更改的文件。");
            if (Options.Mode == Mode.Uninstall && Managed == 0 && Matches > 0 && !Options.IncludeExisting)
                text.AppendLine("发现手动安装的文件。如要移除，请在修复选项中勾选“包括手动安装”。");
            if (OldOwners != NewOwners) text.AppendLine("将更新本机安装记录。");
            text.AppendLine("备份位置　" + Context.Dir);
            foreach (var group in Changes.GroupBy(x => x.Reason))
            {
                text.AppendLine().AppendLine(group.Key + "  ·  " + group.Count() + " 项");
                foreach (var c in group)
                    text.AppendLine("  " + c.Path);
            }
            return text.ToString();
        }
    }
}
