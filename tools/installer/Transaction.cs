using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;

namespace WB14.Setup
{
    internal static class Transaction
    {
#if INSTALLER_TESTS
        internal static Action<string, int> Fault;
#endif
        private static string Temp(string file, string id, bool rollback)
        {
            string legacy = file + ".wb14-" + id.Substring(0, 16) + (rollback ? "-undo" : "") + ".tmp";
            if (legacy.Length < 260) return legacy;
            string shortName = "wb14-" + Guard.Hash(legacy).Substring(0, 20) + ".tmp";
            return Path.Combine(Path.GetDirectoryName(file), shortName);
        }

        private static void Check(string file, string hash)
        {
            Guard.Require(Guard.Digest(file) == hash, "文件已变化，拒绝覆盖 " + file);
        }

        // For unchanged WB14 files the pinned release is itself the backup.
        // Never use this shortcut for modified content or shared dependencies.
        private static bool OriginalInPackage(Profile p, Change c)
        {
            string sha;
            return p.Pack.Files.TryGetValue(c.Path, out sha) && sha == c.Before;
        }

        // The only game-directory writer. No wildcard deletes, extraction by
        // archive path, in-place truncation, or writes through linked parents.
        private static void WriteOne(Profile p, Change c, string id, bool rollback)
        {
            string file = p.Destination(c.Path);
            Guard.Stopped();
            Check(file, c.Before);
            if (c.After == Guard.Missing)
            {
                Guard.Require(c.Before != Guard.Missing, "无删除目标。");
                File.Delete(file);
            }
            else
            {
                Guard.Require(c.Bytes != null && Guard.Hash(c.Bytes) == c.After, "待写入内容校验失败 " + c.Path);
                Guard.Folder(Path.GetDirectoryName(file));
                string temp = Temp(file, id, rollback);
                Guard.NewFile(temp, c.Bytes);
                for (int attempt = 0; ; attempt++)
                {
                    Guard.Stopped();
                    Check(temp, c.After);
                    Check(file, c.Before);
                    if (c.Before == Guard.Missing)
                    {
                        File.Move(temp, file);
                        break;
                    }
                    try
                    {
#if INSTALLER_TESTS
                        if (Fault != null) Fault("replace", attempt);
#endif
                        File.Replace(temp, file, null);
                        break;
                    }
                    catch (IOException error)
                    {
                        // Sharing/lock violations or ERROR_UNABLE_TO_REMOVE_REPLACED.
                        // Never retry a partial rename, a changed file or an ACL failure.
                        int code = error.HResult & 0xffff;
                        if (attempt >= 3 || (code != 32 && code != 33 && code != 1175)) throw;
                        p.Trace.Write("替换暂时失败 " + code + "，重新核对后重试 " + c.Path);
                        Thread.Sleep(80 << attempt);
                    }
                }
            }
            Check(file, c.After);
            p.Trace.Write((rollback ? "已撤回 " : "已完成 ") + c.Record);
        }
        private static void RemoveKnownTemp(Profile p, string file, string id, string hash, bool undo)
        {
            string t = Temp(file, id, undo);
            if (!Guard.Probe(t, false)) return;
            if (Guard.Digest(t) == hash)
            {
                Guard.Stopped();
                File.Delete(t);
            }
            else
                p.Trace.Write("保留未识别的临时文件 " + t);
        }
        internal static List<Change> InspectRecovery(Profile p, string journal, out string id)
        {
            var list = p.ReadJournal(journal, out id);
            foreach (var c in list)
            {
                var path = p.Destination(c.Path);
                string actual = Guard.Digest(path);
                Guard.Require(actual == c.Before || actual == c.After,
                              "中断后文件被修改，请先保留并核对该文件 " + path);
                if (c.Before == Payload.InitialMainSha && c.Path == Payload.Main &&
                    !Guard.Probe(p.BackupPath(c.Before), false))
                    throw new InvalidDataException(
                        "原 rc.3 助手的卸载尚未完成。请用 1.0.0 助手先撤回原操作，再升级。");
                if (c.Before != Guard.Missing && !OriginalInPackage(p, c)) Check(p.BackupPath(c.Before), c.Before);
            }
            return list;
        }
        private static void Rollback(Profile p, string journal)
        {
            Guard.Stopped();
            Guard.ValidateGame(p.Root);
            string id;
            var list = InspectRecovery(p, journal, out id);
            list.Reverse();
            foreach (var c in list)
            {
                string file = p.Destination(c.Path);
                RemoveKnownTemp(p, file, id, c.After, false);
                RemoveKnownTemp(p, file, id, c.Before, true);
                if (Guard.Digest(file) != c.Before)
                {
                    var bytes = c.Before == Guard.Missing ? null
                                : OriginalInPackage(p, c) ? p.Pack.Data[c.Path]
                                                          : p.VerifiedBackup(c.Before);
                    WriteOne(p, new Change(c.Path, c.After, c.Before, "撤回", bytes), id, true);
                }
            }
            foreach (var c in list)
                Check(p.Destination(c.Path), c.Before);
            Check(p.Journal, journal);
            File.Delete(p.Journal);
            p.Trace.Write("所有目标均已核对，已回到操作前状态。");
        }

        internal static void Apply(Plan preview, Action<int, int, string> progress)
        {
            var p = preview.Context;
            var log = p.Trace;
            Guard.Stopped();
            Guard.Require(log.FileName != null, "无法写入操作日志，请先确认本地目录可写。");
            Guard.Require(preview.CanRun, "当前预览不可执行，请重新检查。");
            using (var gate = new Mutex(false, @"Local\WB14.Setup." + p.Key))
            {
                bool taken = false;
                try
                {
                    try
                    {
                        taken = gate.WaitOne(0);
                    }
                    catch (AbandonedMutexException)
                    {
                        taken = true;
                    }
                    Guard.Require(taken, "另一个安装助手正在处理此目录。");
                    Guard.Require(Guard.ValidateGame(p.Root) == p.Root, "游戏目录已变化。");
                    progress(0, 1, "正在复核预览");
                    var plan = Plan.Build(p, preview.Options);
                    Guard.Require(plan.CanRun && plan.Fingerprint == preview.Fingerprint,
                                  "预览后有文件或选项变化，未写入。请重新检查。");
                    Guard.Folder(p.Dir);
                    // File lock also serializes separate Windows sessions of this user.
                    string lockPath = Guard.Under(p.Dir, "active.lock");
                    Guard.Probe(lockPath, false);
                    using (File.Open(lockPath, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None))
                    {
                        if (plan.Options.Mode == Mode.Recover)
                        {
                            Rollback(p, plan.JournalHash);
                            return;
                        }
                        Guard.Require(!p.Pending, "存在未完成的操作。");
                        Check(p.Index, plan.StateHash);
                        Commit(plan, progress);
                    }
                }
                finally
                {
                    if (taken) gate.ReleaseMutex();
                }
            }
        }
        private static void Commit(Plan plan, Action<int, int, string> progress)
        {
            var p = plan.Context;
            var log = p.Trace;
            var changes = new List<Change>(plan.Changes);
            if (plan.NewOwners != plan.OldOwners)
            {
                byte[] bytes = String.IsNullOrEmpty(plan.NewOwners) ? null : p.Protect(plan.NewOwners);
                changes.Add(new Change(Profile.State, plan.StateHash,
                                       bytes == null ? Guard.Missing : Guard.Hash(bytes), "安装记录", bytes));
            }
            Guard.Require(changes.Count > 0 &&
                              changes.Select(x => x.Path).Distinct(Guard.IgnoreCase).Count() == changes.Count,
                          "操作为空或存在重复路径。");
            string id = Guard.Hash(Guid.NewGuid().ToString("N"));
            log.Write("开始事务 " + id + "  备份目录 " + p.Dir);
            int total = changes.Count * 2;
            int i = 0;
            foreach (var c in changes)
            {
                string file = p.Destination(c.Path);
                Check(file, c.Before);
                if (!OriginalInPackage(p, c)) p.Backup(file, c.Before);
                Guard.Require(!Guard.Probe(Temp(file, id, false), false) &&
                              !Guard.Probe(Temp(file, id, true), false), "暂存位置冲突。");
                log.Write("预备 " + c.Reason + " " + c.Record);
                progress(++i, total, "备份与校验");
            }
            Guard.Require(log.FileName != null, "无法保存操作日志，未安装。");
            Guard.Stopped();
            byte[] transaction = p.Protect(id + "\n" + String.Join("\n", changes.Select(c => c.Record)));
            string journal = Guard.Hash(transaction);
            Profile.PublishNew(p.Journal, transaction);
            try
            {
                Check(p.Journal, journal);
#if INSTALLER_TESTS
                int index = 0;
#endif
                foreach (var c in changes)
                {
#if INSTALLER_TESTS
                    if (Fault != null) Fault("before", index);
#endif
                    WriteOne(p, c, id, false);
#if INSTALLER_TESTS
                    if (Fault != null) Fault("after", index);
                    index++;
#endif
                    progress(++i, total, c.Reason);
                }
                foreach (var c in changes)
                    Check(p.Destination(c.Path), c.After);
                if (plan.Options.Mode == Mode.Install)
                    foreach (var item in p.Pack.Files)
                        Check(p.Destination(item.Key), item.Value);
                Guard.Require(log.FileName != null, "写日志失败，已中止。");
                Check(p.Journal, journal);
                File.Delete(p.Journal);
                log.Write("事务已提交 " + id);
            }
            catch (Exception error)
            {
                log.Error("执行失败，尝试撤回本次操作", error);
                try
                {
                    Rollback(p, journal);
                }
                catch (Exception recovery)
                {
                    log.Error("撤回未完成，已保留备份和操作记录 " + p.Dir, recovery);
                    throw new AggregateException("操作中断。请退出游戏并解决文件冲突，再使用“撤回未完成操作”。",
                                                 error, recovery);
                }
                throw new IOException("操作失败，本次修改已撤回。" + error.Message, error);
            }
        }
    }
}
