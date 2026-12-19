WB14 安装与卸载助手 1.2.0
适用于《怪物猎人 荒野》Windows x64 正式版，内含 WB14 L0 2.0.0 单人玩家包
盾斧、操虫棍可独立使用。已用助手安装时无需再叠装同版玩家 ZIP。

开始前
请先退出游戏，保留配置与已有模组的备份。若通过 Fluffy 等管理器安装了
WB14，请先在原管理器中停用它。不要同时安装观察 SDK 和玩家版。
助手离线运行，需要 Windows 的 .NET Framework 4.8，无需 Python。程序未签名。
请从项目发布页下载，先核对 SHA256SUMS.txt。解压至游戏目录以外再运行。

安装和检查
1. 双击 WB14-Setup.exe。助手尝试识别 Steam 正式版并只读检查。
2. 可直接在“游戏目录”中手填或粘贴绝对路径，按回车检查。也可点击“浏览”
   或把文件夹、MonsterHunterWilds.exe 拖进输入框。支持中文、空格和外层双引号。
   目标目录应同时含 MonsterHunterWilds.exe 与 re_chunk_000.pak。
3. 双击检查项查看详情。281 个玩家文件来自本次发布的同一份玩家包。
   缺失文件可直接补齐。内容不同的文件默认不替换，核实归属后才能勾选替换。
4. 如需补前置，请在“修复选项”中选择本地来源。留空就不安装对应前置。
   点击“只修复前置”或“安装 / 修复”，核对目录、文件列表和备份位置后确认。
   如果前置没有全部核验，请先阅读检查结果，再决定是否进游戏。

盾斧加载修复和版本核对
如果看见 wp09.load 或找不到 wb14.wp09_engine，请检查游戏根目录下的
reframework/autorun/wb14/wp09_engine.lua 和配套的统一入口。
升级前备份现有文件，打开“修复选项”，勾选“备份并替换不同的玩家文件”。
从完整的 rc.6-hotfix.8、.9 或 .10 升级，预览应仅替换两份 Lua。
从 rc.3、rc.3-hotfix.1 或 HUD02 升级，预览应替换两份 Lua 和一份字体，
新增 36 份私有资源。预览与上述不符时先取消，核对文件来源。
重新启动游戏后按 F9，检查标题显示 v2.0.0。
助手分别检查磁盘 DLL、版本文件和上次启动记录。若记录不同，先核实 DLL，
再重启游戏复查。早于 Nightly 01428 的构建可能遇到延迟加载路径问题。
已核验 01438 和 01473 的 DLL。未知版本请自行核实，助手不会替换已有 DLL。

依赖获取
助手不含第三方原件，也不会自动联网或启动游戏。可用“复制来源”获取链接。
  Ascendance Long Sword 1.20  可选。如需太刀扩展，使用完整 1.20 FMM ZIP
  助手核对 34 个运行文件。仅选择来源后才补缺，文件有差异时拒绝混装。
  https://www.bilibili.com/video/BV12hUAzbEvK/
  REFramework  选择 dinput8.dll 或只含一份目标 DLL 的 ZIP
  https://github.com/praydog/REFramework-nightly/releases/tag/nightly-01473-c79beac7c6e7cc9b12c4931006fba33d731a5adf
  REFramework-D2D  可选，支持数字与盾斧覆盖层
  https://github.com/cursey/reframework-d2d
必需项只有 REFramework 和松散文件加载。现有 DLL 和个人配置不会被覆盖。
其他版本请自行核对安装。可勾选启用松散文件加载。
助手先备份现有 re2_fw_config.txt，再更新 LooseFileLoader_Enabled。

卸载与恢复
再次检查同一目录，点击“卸载 WB14”并查看预览。默认只处理本用户通过助手
安装的文件，还原被替换的原文件。手动安装的同版本文件需另行勾选才会移除。
个人配置、存档、共享前置和加载设置保留。若两个关键脚本被修改，请先备份并核对。
从手动旧版升级后，默认卸载会还原被替换的文件，保留未变的手动文件。
若旧版也由助手安装，升级会沿用最初的安装记录，卸载恢复至首次安装前。
若上一轮安装或卸载中断，请先用执行该操作的原版助手撤回，再升级。
替换遇到短暂文件占用时最多重试三次，写入中断时助手尝试撤回。强制关闭后请用同一 Windows 用户打开助手，
选回原目录并按提示撤回未完成操作。遇到外部改动时先保留现场和日志。

日志与备份
点击“导出完整日志”另存为新的 .log 文件。默认保存在
%LOCALAPPDATA%\WB14\Installer\logs
若无法创建默认日志，尝试使用 %TEMP%\WB14\logs。
安装记录与备份在 %LOCALAPPDATA%\WB14\Installer\profiles，请勿提前删除。
日志可能包含本机用户名、目录、文件名和错误堆栈，分享前请先检查隐私。

玩家说明、命令行参数与故障处理
https://github.com/OranImp/Wilds-Bracer-WB14/blob/main/docs/INSTALLER.md
https://github.com/OranImp/Wilds-Bracer-WB14/releases
