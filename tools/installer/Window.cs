using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace WB14.Setup
{
    internal sealed partial class MainWindow : Form
    {
        private static readonly Color Dark = Color.FromArgb(20, 44, 60), Teal = Color.FromArgb(0, 112, 107),
                                      Paper = Color.FromArgb(242, 246, 248), Muted = Color.FromArgb(73, 97, 110),
                                      Warn = Color.FromArgb(158, 85, 9), Red = Color.FromArgb(172, 60, 45);
        private const AnchorStyles Span = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        private const AnchorStyles FillAll = Span | AnchorStyles.Bottom;
        private const AnchorStyles RightTop = AnchorStyles.Top | AnchorStyles.Right;
        private readonly Log log;
        private readonly Payload payload;
        private readonly string home;
        private readonly ToolTip help = new ToolTip();
        private readonly List<Button> tabs = new List<Button>();
        private readonly List<Panel> views = new List<Panel>();
        private readonly TextBox game = new TextBox(), asc = new TextBox(), refPath = new TextBox(),
                                 d2d = new TextBox(), trace = new TextBox();
        private readonly CheckBox replace = new CheckBox(), include = new CheckBox(), loader = new CheckBox(),
                                  all = new CheckBox();
        private readonly ListView files = new ListView();
        private readonly ProgressBar meter = new ProgressBar();
        private readonly Panel pathBar = new Panel(), body = new Panel(), footer = new Panel();
        private Label heading, summary, message;
        private Button install, remove, deps, undo, export;
        private Plan last;
        private bool busy;
        private int page;
        private Font small, bold;
        private static T Place<T>(Control host, T c, int x, int y, int w, int h,
                                  AnchorStyles anchor = AnchorStyles.Top | AnchorStyles.Left)
            where T : Control
        {
            c.Bounds = new Rectangle(x, y, w, h);
            c.Anchor = anchor;
            host.Controls.Add(c);
            return c;
        }
        private Label TextAt(Control host, string title, int x, int y, int w, int h, Color color, Font font = null,
                             AnchorStyles anchor = AnchorStyles.Top | AnchorStyles.Left)
        {
            return Place(host,
                         new Label { Text = title, Font = font ?? Font, ForeColor = color,
                                     BackColor = Color.Transparent, AutoEllipsis = true,
                                     TextAlign = ContentAlignment.MiddleLeft, UseMnemonic = false },
                         x, y, w, h, anchor);
        }
        private Button ButtonAt(Control host, string title, int x, int y, int w, int h, Action action,
                                Color background, Color foreground,
                                AnchorStyles anchor = AnchorStyles.Top | AnchorStyles.Left)
        {
            var button = Place(host,
                               new Button { Text = title, FlatStyle = FlatStyle.Flat, BackColor = background,
                                            ForeColor = foreground, Font = bold, Cursor = Cursors.Hand,
                                            UseVisualStyleBackColor = false },
                               x, y, w, h, anchor);
            button.FlatAppearance.BorderSize = 0;
            button.Click += (s, e) => action();
            return button;
        }
        private void Input(Control host, TextBox box, string name, int x, int y, int w)
        {
            box.AccessibleName = name;
            box.Font = new Font("Microsoft YaHei UI", 10f);
            box.BorderStyle = BorderStyle.FixedSingle;
            box.AllowDrop = true;
            box.DragEnter += (s, e) =>
            {
                if (e.Data.GetDataPresent(DataFormats.FileDrop)) e.Effect = DragDropEffects.Copy;
            };
            box.DragDrop += (s, e) =>
            {
                var paths = e.Data.GetData(DataFormats.FileDrop) as string[];
                if (!busy && paths != null && paths.Length == 1) box.Text = paths[0];
            };
            Place(host, box, x, y, w, 30, Span);
        }
        internal MainWindow(string location, Log logger, Payload pack)
        {
            home = location;
            log = logger;
            payload = pack;
            SuspendLayout();
            Text = "WB14  ·  安装与卸载助手 " + Payload.SetupVersion;
            StartPosition = FormStartPosition.CenterScreen;
            Font = new Font("Microsoft YaHei UI", 9.5f);
            small = new Font("Microsoft YaHei UI", 9f);
            bold = new Font("Microsoft YaHei UI", 9.5f, FontStyle.Bold);
            ForeColor = Dark;
            BackColor = Paper;
            AutoScaleDimensions = new SizeF(96, 96);
            AutoScaleMode = AutoScaleMode.Dpi;
            ClientSize = new Size(956, 652);
            MinimumSize = new Size(820, 572);
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            var bar = Place(this, new Panel { BackColor = Dark }, 0, 0, 956, 68, Span);
            Place(bar, new PictureBox { Image = Icon.ToBitmap(), SizeMode = PictureBoxSizeMode.Zoom }, 22, 13, 42,
                  42);
            TextAt(bar, "WB14   安装与卸载助手", 76, 6, 440, 34, Color.White,
                   new Font("Microsoft YaHei UI", 15f, FontStyle.Bold));
            TextAt(bar, "Monster Hunter Wilds   /   玩家版 " + Payload.Version, 78, 36, 510, 22,
                   Color.FromArgb(172, 209, 211), small);
            export = ButtonAt(bar, "导出完整日志", 792, 16, 140, 36, Export, Color.FromArgb(39, 73, 90),
                              Color.White, RightTop);
            Place(this, pathBar, 24, 80, 908, 62, Span);
            pathBar.BackColor = Color.White;
            TextAt(pathBar, "游戏目录", 14, 11, 80, 38, Dark, bold);
            Input(pathBar, game, "游戏安装目录，可直接输入或粘贴", 96, 18, 494);
            help.SetToolTip(game, "输入或粘贴游戏根目录，也可以拖入文件夹或 MonsterHunterWilds.exe，按回车检查。");
            game.KeyDown += (s, e) =>
            {
                if (e.KeyCode == Keys.Enter)
                {
                    e.SuppressKeyPress = true;
                    Scan();
                }
            };
            game.TextChanged += (s, e) =>
            {
                if (heading != null && !busy) InvalidateScan();
            };
            ButtonAt(pathBar, "浏览…", 602, 13, 78, 35, Browse, Paper, Dark, RightTop);
            ButtonAt(pathBar, "自动识别", 688, 13, 98, 35, () => Find(false), Paper, Dark, RightTop);
            ButtonAt(pathBar, "检查", 794, 13, 98, 35, Scan, Teal, Color.White, RightTop);
            heading = TextAt(this, "选择游戏安装目录", 26, 149, 904, 34, Dark,
                             new Font("Microsoft YaHei UI", 13.5f, FontStyle.Bold), Span);
            summary = TextAt(this, "可直接输入或粘贴路径，按回车检查。", 27, 184, 902, 26, Muted, Font, Span);
            Place(this, body, 24, 218, 908, 350, FillAll);
            body.BackColor = Color.White;
            string[] names = { "检查结果", "修复选项", "操作日志" };
            for (int i = 0; i < 3; i++)
            {
                int tab = i;
                tabs.Add(ButtonAt(body, names[i], i * 122, 0, 122, 40, () => SelectTab(tab), Color.White, Dark));
                var panel = Place(body, new Panel { BackColor = Color.White }, 0, 44, 908, 306, FillAll);
                views.Add(panel);
            }
            Place(body, all, 699, 5, 198, 30, RightTop);
            all.Text = "显示全部玩家文件";
            all.CheckedChanged += (s, e) => Populate();
            files.View = View.Details;
            files.FullRowSelect = true;
            files.GridLines = false;
            files.MultiSelect = false;
            files.BorderStyle = BorderStyle.None;
            files.ShowItemToolTips = true;
            files.Font = small;
            files.Columns.Add("检查项", 90);
            files.Columns.Add("状态", 102);
            files.Columns.Add("文件或依赖", 305);
            files.Columns.Add("说明", 370);
            Place(views[0], files, 10, 2, 888, 292, FillAll);
            files.SizeChanged += (s, e) => Columns();
            files.DoubleClick += (s, e) =>
            {
                if (files.SelectedItems.Count == 1)
                    MessageBox.Show(this, files.SelectedItems[0].ToolTipText, "检查详情");
            };
            SetupOptions(views[1]);
            trace.Multiline = true;
            trace.ReadOnly = true;
            trace.BorderStyle = BorderStyle.None;
            trace.WordWrap = false;
            trace.ScrollBars = ScrollBars.Both;
            trace.BackColor = Color.White;
            trace.Font = new Font("Consolas", 9f);
            Place(views[2], trace, 14, 8, 880, 288, FillAll);
            Place(this, footer, 0, 580, 956, 72, AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right);
            footer.BackColor = Color.White;
            message = TextAt(footer, "只读检查不会修改游戏文件", 24, 13, 470, 43, Muted, small, Span);
            install = ButtonAt(footer, "安装 / 修复", 768, 14, 164, 44, () => Preview(Mode.Install), Teal,
                               Color.White, RightTop);
            remove = ButtonAt(footer, "卸载 WB14", 624, 14, 132, 44, () => Preview(Mode.Uninstall), Paper, Red,
                              RightTop);
            deps = ButtonAt(footer, "只修复前置", 480, 14, 132, 44, () => Preview(Mode.Dependencies), Paper, Dark,
                            RightTop);
            undo = ButtonAt(footer, "撤回未完成操作", 708, 14, 224, 44, () => Preview(Mode.Recover), Warn,
                            Color.White, RightTop);
            Place(footer, meter, 0, 0, 956, 5, Span);
            meter.Visible = false;
            SelectTab(0);
            RefreshButtons();
            Load += (s, e) => FitScreen(this);
            Shown += (s, e) =>
            {
                if (String.IsNullOrWhiteSpace(game.Text)) Find(true);
            };
            FormClosing += (s, e) =>
            {
                if (busy)
                {
                    e.Cancel = true;
                    message.Text = "请等当前操作完成再关闭助手。";
                }
            };
            ResumeLayout(true);
        }
        private static void FitScreen(Form window)
        {
            Rectangle area = Screen.FromControl(window).WorkingArea;
            if (window.Width <= area.Width && window.Height <= area.Height) return;
            window.MinimumSize = new Size(Math.Min(window.MinimumSize.Width, area.Width),
                                          Math.Min(window.MinimumSize.Height, area.Height));
            window.Size = new Size(Math.Min(window.Width, area.Width), Math.Min(window.Height, area.Height));
            window.Location = new Point(area.Left + (area.Width - window.Width) / 2,
                                        area.Top + (area.Height - window.Height) / 2);
        }
        private void SetupOptions(Panel pageView)
        {
            pageView.AutoScroll = true;
            var options = Place(pageView, new Panel(), 12, 0, 856, 284);
            TextAt(options, "盾斧和操虫棍可独立运行。按需选择本地文件，留空时仅检查，已有前置不会被覆盖。", 3, 1, 843, 28,
                   Muted, small);
            SourceRow(options, asc, 36, "太刀 1.20（可选）", "https://www.bilibili.com/video/BV12hUAzbEvK/", true);
            SourceRow(options, refPath, 78, "REFramework", RefBuilds.Source, false);
            SourceRow(options, d2d, 120, "D2D（可选）", "https://github.com/cursey/reframework-d2d", false);
            Check(options, loader, 163, "启用松散文件加载   ·   仅更新 LooseFileLoader_Enabled，先备份配置");
            Check(options, replace, 199, "备份并替换不同的玩家文件   ·   可能包括手动修改的 WB14 脚本");
            Check(options, include, 235, "卸载时包括手动安装的同版 WB14 文件   ·   只移除与清单完全一致的文件");
        }
        private void Check(Panel host, CheckBox box, int y, string text)
        {
            Place(host, box, 5, y, 840, 30);
            box.Text = text;
        }
        private void SourceRow(Panel host, TextBox input, int y, string caption, string url, bool zip)
        {
            TextAt(host, caption, 4, y, 141, 31, Dark, bold);
            Input(host, input, caption, 145, y + 2, 488);
            help.SetToolTip(input, zip ? "选择完整的 1.20 FMM ZIP，或拖入此框。"
                                       : "选择已核验的 DLL 或包含该 DLL 的 ZIP。");
            ButtonAt(host, zip ? "选择 ZIP" : "DLL / ZIP", 643, y - 2, 102, 34,
                     () =>
                     {
                         using (var dialog =
                                    new OpenFileDialog { Title = "选择 " + caption, CheckFileExists = true,
                                                         Filter = zip ? "原版 FMM 压缩包|*.zip"
                                                                      : "DLL 或 ZIP|*.dll;*.zip" })
                         {
                             if (dialog.ShowDialog(this) == DialogResult.OK) input.Text = dialog.FileName;
                         }
                     },
                     Paper, Dark);
            ButtonAt(host, "复制来源", 754, y - 2, 98, 34,
                     () =>
                     {
                         try
                         {
                             Clipboard.SetText(url);
                             message.Text = caption + " 来源链接已复制。";
                         }
                         catch (Exception e)
                         {
                             log.Error("复制链接", e);
                             MessageBox.Show(this, url, caption);
                         }
                     },
                     Paper, Teal);
        }

        private void Columns()
        {
            if (files.Columns.Count != 4) return;
            int width = Math.Max(635, files.ClientSize.Width - SystemInformation.VerticalScrollBarWidth - 4);
            int n = (int) (width * .12);
            files.Columns[0].Width = n;
            files.Columns[1].Width = n;
            files.Columns[2].Width = (int) (width * .33);
            files.Columns[3].Width = width - 2 * n - files.Columns[2].Width;
        }
        private void SelectTab(int index)
        {
            page = index;
            for (int i = 0; i < views.Count; i++)
            {
                views[i].Visible = i == index;
                tabs[i].BackColor = i == index ? Teal : Color.White;
                tabs[i].ForeColor = i == index ? Color.White : Muted;
            }
            all.Visible = page == 0;
            if (page == 2)
            {
                trace.Text = log.All;
                trace.SelectionStart = trace.TextLength;
                trace.ScrollToCaret();
            }
            RefreshButtons();
        }
        private void Populate()
        {
            files.BeginUpdate();
            files.Items.Clear();
            if (last != null)
            {
                foreach (var r in last.Results.OrderBy(x => x.Area == "玩家包" ? 2
                                                            : x.Area == "前置" ? 0
                                                                               : 1)
                             .ThenByDescending(x => (int) x.Level))
                {
                    if (r.Area == "玩家包" && !all.Checked &&
                        (r.Level == Level.Good || last.Matches == 0 && last.Different == 0))
                        continue;
                    var item = new ListViewItem(new[] { r.Area, r.Status, r.Name, r.Hint });
                    item.ToolTipText =
                        r.Area + "    " + r.Status + Environment.NewLine + r.Name + Environment.NewLine + r.Hint;
                    item.UseItemStyleForSubItems = false;
                    item.SubItems[1].ForeColor = r.Level == Level.Good      ? Teal
                                                 : r.Level == Level.Info    ? Muted
                                                 : r.Level == Level.Problem ? Red
                                                                            : Warn;
                    files.Items.Add(item);
                }
                if (!all.Checked && (last.Matches == 281 || last.Missing == 281))
                {
                    var row = new ListViewItem(new[] { "玩家包", last.Matches == 281 ? "完整" : "未安装",
                                                       "WB14 L0 " + Payload.Version,
                                                       last.Matches == 281 ? "281 个文件均与清单一致。"
                                                                           : "可从内置玩家包安装 281 个文件。" });
                    row.ForeColor = last.Matches == 281 ? Teal : Muted;
                    row.ToolTipText = row.SubItems[3].Text;
                    files.Items.Add(row);
                }
            }
            files.EndUpdate();
            Columns();
        }
        private void RefreshButtons()
        {
            bool pending = last != null && last.Pending;
            bool allow = !busy && last != null && !last.Running;
            undo.Visible = pending;
            undo.Enabled = allow;
            remove.Visible = install.Visible = !pending;
            deps.Visible = !pending && page == 1;
            install.Enabled = allow;
            deps.Enabled = allow;
            remove.Enabled = allow;
            message.Width = (deps.Visible ? deps.Left : pending ? undo.Left : remove.Left) - message.Left - 12;
        }
        private void ClearChoices()
        {
            replace.Checked = include.Checked = loader.Checked = false;
            asc.Clear();
            refPath.Clear();
            d2d.Clear();
        }
        private void InvalidateScan()
        {
            last = null;
            ClearChoices();
            help.SetToolTip(game, "输入或粘贴游戏根目录，也可拖入文件夹或游戏 EXE，按回车检查。");
            heading.Text = "请检查新目录";
            heading.ForeColor = Dark;
            summary.Text = "支持手动输入、粘贴和拖入目录。按回车检查。";
            message.Text = "游戏目录已更改，之前的结果已清除。";
            Populate();
            RefreshButtons();
        }
        private void Busy(bool value, string status)
        {
            busy = value;
            pathBar.Enabled = body.Enabled = export.Enabled = !value;
            meter.Visible = value;
            meter.Value = 0;
            meter.Style = ProgressBarStyle.Marquee;
            message.Text = status;
            help.SetToolTip(message, status);
            RefreshButtons();
        }
        private void Fail(Exception error)
        {
            log.Error("界面操作失败", error);
            Busy(false, "未完成，请查看或导出完整日志。");
            if (last != null && last.Context != null)
            {
                try
                {
                    last.Pending = last.Context.Pending;
                    RefreshButtons();
                }
                catch (Exception ex)
                {
                    log.Error("检查未完成操作", ex);
                }
            }
            SelectTab(2);
            MessageBox.Show(this,
                            error.Message + Environment.NewLine + Environment.NewLine +
                                (log.FileName == null ? "请点击“导出完整日志”。" : "日志已保存到 " + log.FileName),
                            "操作未完成", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        private void Browse()
        {
            using (var dialog =
                       new FolderBrowserDialog { Description = "选择包含 MonsterHunterWilds.exe 的游戏安装目录",
                                                 ShowNewFolderButton = false })
            {
                if (dialog.ShowDialog(this) == DialogResult.OK)
                {
                    game.Text = dialog.SelectedPath;
                    Scan();
                }
            }
        }
        private async void Find(bool first)
        {
            if (busy) return;
            string original = game.Text;
            Busy(true, "正在识别 Steam 正式版目录…");
            try
            {
                var found = await Task.Run(() => Steam.Find(log));
                Busy(false, "");
                if (found.Count != 1)
                {
                    message.Text = found.Count == 0 ? "未自动找到游戏，请手填目录或点击浏览。"
                                                    : "检测到多个游戏目录，请手动选择。";
                    if (game.Text.Length == 0) game.Focus();
                    return;
                }
                if (first && !String.IsNullOrWhiteSpace(game.Text)) return;
                if (!String.IsNullOrWhiteSpace(original) && !Guard.IgnoreCase.Equals(original, found[0]) &&
                    MessageBox.Show(this, "改用以下目录进行检查？\r\n\r\n" + found[0], "自动识别",
                                    MessageBoxButtons.OKCancel, MessageBoxIcon.Question,
                                    MessageBoxDefaultButton.Button2) != DialogResult.OK)
                    return;
                game.Text = found[0];
                Scan();
            }
            catch (Exception ex)
            {
                Fail(ex);
            }
        }
        private async void Scan()
        {
            if (busy) return;
            var path = game.Text;
            last = null;
            Populate();
            Busy(true, "正在逐项核对文件和前置…");
            try
            {
                log.Write("用户选择目录 " + path);
                var result =
                    await Task.Run(() => Plan.Build(new Profile(path, home, payload, log), new Options()));
                ShowPlan(result);
            }
            catch (Exception ex)
            {
                heading.Text = "无法检查此目录";
                summary.Text = "请核对路径和读取权限。";
                Fail(ex);
            }
        }
        private void ShowPlan(Plan result)
        {
            // Normalize pasted quotes and executable paths to the actual target folder.
            if (game.Text != result.Context.Root) game.Text = result.Context.Root;
            game.SelectionStart = game.TextLength;
            game.ScrollToCaret();
            help.SetToolTip(game, result.Context.Root + Environment.NewLine +
                                      "可输入、粘贴或拖入目录，按回车重新检查。");
            last = result;
            heading.Text = last.Title;
            heading.ForeColor = last.Pending || last.Conflicts != 0 ? Red : last.Problems > 0 ? Warn : Teal;
            summary.Text = last.Summary;
            Busy(false, last.Running          ? "游戏仍在运行，请正常退出后重新检查。"
                        : last.Pending        ? "需先撤回，再进行新的安装。"
                        : last.VersionWarning ? "框架版本记录有差异，请双击检查项查看详情。"
                        : last.Problems != 0  ? "打开修复选项选择前置与替换范围。"
                                              : "已完成文件检查。");
            SelectTab(0);
            Populate();
        }
        private static string Source(TextBox box)
        {
            return String.IsNullOrWhiteSpace(box.Text) ? null : Guard.Clean(box.Text);
        }
        private Options Choices(Mode mode)
        {
            var o = new Options { Mode = mode, IncludeExisting = mode == Mode.Uninstall && include.Checked,
                                  Replace = mode == Mode.Install && replace.Checked };
            if (mode == Mode.Install || mode == Mode.Dependencies)
            {
                o.EnableLoader = loader.Checked;
                o.Ref = Source(refPath);
                o.Asc = Source(asc);
                o.D2D = Source(d2d);
            }
            return o;
        }
        private bool Confirm(Plan plan)
        {
            using (var f = new Form())
            {
                f.StartPosition = FormStartPosition.CenterParent;
                f.ShowInTaskbar = false;
                f.Font = Font;
                f.BackColor = Paper;
                f.Icon = Icon;
                f.AutoScaleDimensions = new SizeF(96, 96);
                f.AutoScaleMode = AutoScaleMode.Dpi;
                f.ClientSize = new Size(720, 500);
                f.MinimumSize = new Size(620, 405);
                f.Load += (s, e) => FitScreen(f);
                f.Text = "WB14   /   确认操作范围";
                string action = plan.Options.Mode == Mode.Install     ? "安装 / 修复"
                                : plan.Options.Mode == Mode.Uninstall ? "卸载 WB14"
                                : plan.Options.Mode == Mode.Recover   ? "撤回操作"
                                                                      : "修复前置";
                TextAt(f,
                       plan.CanRun             ? action + "    ·    " + plan.Changes.Count + " 个文件"
                       : plan.Blocks.Count > 0 ? "需要先解决以下问题"
                                               : "无需更改文件",
                       18, 8, 670, 39, plan.Blocks.Count > 0 ? Red : Dark,
                       new Font("Microsoft YaHei UI", 13f, FontStyle.Bold), Span);
                var preview =
                    Place(f,
                          new TextBox { ReadOnly = true, Multiline = true, ScrollBars = ScrollBars.Vertical,
                                        BorderStyle = BorderStyle.FixedSingle, BackColor = Color.White,
                                        Text = plan.Description(), Font = small },
                          18, 55, 684, 370, FillAll);
                preview.Select(0, 0);
                var back = ButtonAt(f, plan.CanRun ? "取消" : "关闭", 426, 443, 110, 38,
                                    () => f.DialogResult = DialogResult.Cancel, Color.White, Dark,
                                    AnchorStyles.Right | AnchorStyles.Bottom);
                var ok = ButtonAt(f, "确认" + action, 548, 443, 154, 38, () => f.DialogResult = DialogResult.OK,
                                  plan.Options.Mode == Mode.Uninstall ? Red : Teal, Color.White,
                                  AnchorStyles.Right | AnchorStyles.Bottom);
                ok.Enabled = plan.CanRun;
                f.AcceptButton = back;
                f.CancelButton = back;
                return f.ShowDialog(this) == DialogResult.OK && plan.CanRun;
            }
        }
        private async void Preview(Mode mode)
        {
            if (last == null || busy) return;
            try
            {
                var options = Choices(mode);
                var p = last.Context;
                Busy(true, "准备预览，尚未写入…");
                var plan = await Task.Run(() => Plan.Build(p, options));
                Busy(false, "预览完成。尚未写入。");
                if (!Confirm(plan))
                {
                    if (plan.Blocks.Count > 0 && mode != Mode.Recover) SelectTab(1);
                    return;
                }
                Busy(true, "重新检查文件并建立备份…");
                var tick = new Progress<Tuple<int, int, string>>(
                    x =>
                    {
                        if (busy)
                        {
                            message.Text = x.Item3 + "   " + x.Item1 + " / " + x.Item2;
                            meter.Style = ProgressBarStyle.Continuous;
                            meter.Value = Math.Min(100, 100 * x.Item1 / Math.Max(1, x.Item2));
                        }
                    });
                var writer = (IProgress<Tuple<int, int, string>>) tick;
                await Task.Run(() => Transaction.Apply(plan, (i, t, s) => writer.Report(Tuple.Create(i, t, s))));
                var after = await Task.Run(() => Plan.Build(p, new Options()));
                ClearChoices();
                ShowPlan(after);
                string result = mode == Mode.Recover ? "已撤回未完成的操作。"
                                : mode == Mode.Uninstall
                                    ? "卸载操作完成。保留 " + plan.Kept + " 个已修改或原有文件。"
                                : after.Problems > 0 ? "写入已完成，仍有项目需要核对。"
                                                     : "已完成写入和复核。";
                message.Text = result;
                MessageBox.Show(this,
                                result + Environment.NewLine + after.Summary + Environment.NewLine +
                                    "操作记录与备份位于 " + p.Dir,
                                "WB14 安装助手", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            catch (Exception e)
            {
                Fail(e);
            }
        }
        private void Export()
        {
            using (var save = new SaveFileDialog {
                Title = "另存完整日志为新文件（含本机目录，分享前请核对）", Filter = "操作日志|*.log",
                FileName = "WB14-" + DateTime.Now.ToString("yyyyMMdd-HHmmss-fff") + ".log", OverwritePrompt = false
            })
            {
                if (save.ShowDialog(this) != DialogResult.OK) return;
                try
                {
                    if (File.Exists(save.FileName))
                    {
                        MessageBox.Show(this, "已有同名日志，请换一个文件名导出。", "保留原日志");
                        return;
                    }
                    log.Export(save.FileName);
                    message.Text = "完整日志已导出。";
                }
                catch (Exception ex)
                {
                    Fail(ex);
                }
            }
        }
        protected override void Dispose(bool disposing)
        {
            if (disposing) help.Dispose();
            base.Dispose(disposing);
        }
    }
}
