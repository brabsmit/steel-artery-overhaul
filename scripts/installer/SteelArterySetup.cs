using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Steel Artery: Grand Rail-Empire Overhaul Setup")]
[assembly: AssemblyDescription("Standalone clean-room installer for Steel Artery: Grand Rail-Empire Overhaul")]
[assembly: AssemblyProduct("Steel Artery: Grand Rail-Empire Overhaul")]
[assembly: AssemblyVersion("2.2.1.0")]
[assembly: AssemblyFileVersion("2.2.1.0")]

namespace SteelArterySetup
{
    static class Program
    {
        public const string ModVersion = "2.2.1";
        public const string GameVersion = "1.0.6";
        public const string RepoUrl = "https://github.com/brabsmit/steel-artery-overhaul";
        public const string ReleasesApiUrl = "https://api.github.com/repos/brabsmit/steel-artery-overhaul/releases/latest";
        public const string MarkerFile = ".steel_artery_overhaul";
        public const string UninstallRegKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\SteelArteryOverhaul";
        public const string PayloadResourceName = "SteelArtery.payload.zip";
        public const string BannerResourceName = "SteelArtery.banner.jpg";

        [STAThread]
        static int Main(string[] args)
        {
            var opts = CliOptions.Parse(args);
            if (opts.Headless)
            {
                return RunHeadless(opts);
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new InstallerForm(opts));
            return 0;
        }

        static int RunHeadless(CliOptions opts)
        {
            Action<string> log = msg => Console.WriteLine(msg);
            Action<int> prog = p => { };
            try
            {
                if (opts.Uninstall)
                {
                    InstallerEngine.Uninstall(opts.Dest, log, prog);
                    return 0;
                }
                InstallerEngine.Install(opts.SteamPath, opts.Dest, opts.CreateDesktopShortcut, opts.CreateStartMenuShortcut, opts.IgnoreHash, opts.Verify, log, prog);
                return 0;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine("ERROR: " + ex.Message);
                return 1;
            }
        }
    }

    sealed class CliOptions
    {
        public bool Headless;
        public bool Install;
        public bool Uninstall;
        public bool Verify;
        public bool IgnoreHash;
        public bool CreateDesktopShortcut = true;
        public bool CreateStartMenuShortcut = true;
        public string SteamPath = "";
        public string Dest = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Steel Artery - Overhaul");

        public static CliOptions Parse(string[] args)
        {
            var o = new CliOptions();
            if (args == null) return o;
            for (int i = 0; i < args.Length; i++)
            {
                string a = (args[i] ?? "").Trim();
                string al = a.ToLowerInvariant();
                if (al == "--install" || al == "/install") { o.Install = true; o.Headless = true; }
                else if (al == "--uninstall" || al == "/uninstall") { o.Uninstall = true; }
                else if (al == "--quiet" || al == "/quiet" || al == "--headless") { o.Headless = true; }
                else if (al == "--verify") { o.Verify = true; }
                else if (al == "--ignore-hash") { o.IgnoreHash = true; }
                else if (al == "--no-shortcuts") { o.CreateDesktopShortcut = false; o.CreateStartMenuShortcut = false; }
                else if ((al == "--dest" || al == "-dest") && i + 1 < args.Length) { o.Dest = args[++i]; }
                else if ((al == "--steam" || al == "-steam") && i + 1 < args.Length) { o.SteamPath = args[++i]; }
            }
            return o;
        }
    }

    sealed class ManifestFileEntry
    {
        public string path { get; set; }
        public string sha256 { get; set; }
    }

    sealed class ModManifest
    {
        public string mod_version { get; set; }
        public string game_version { get; set; }
        public string love_version { get; set; }
        public string base_exe_sha256 { get; set; }
        public string built { get; set; }
        public List<ManifestFileEntry> files { get; set; }
    }

    static class InstallerEngine
    {
        public static string FindSteelArteryExe(string dir)
        {
            if (string.IsNullOrWhiteSpace(dir) || !Directory.Exists(dir)) return null;
            string exact = Path.Combine(dir, "Steel Artery Train City Builder.exe");
            if (File.Exists(exact)) return exact;
            try
            {
                FileInfo best = null;
                foreach (string f in Directory.GetFiles(dir, "*.exe"))
                {
                    var fi = new FileInfo(f);
                    if (fi.Length > 10L * 1024 * 1024 && (best == null || fi.Length > best.Length))
                        best = fi;
                }
                return best != null ? best.FullName : null;
            }
            catch { return null; }
        }

        public static string DetectSteamInstallDir()
        {
            var roots = new List<string>();
            Action<string> addRoot = r =>
            {
                if (string.IsNullOrWhiteSpace(r)) return;
                string norm = r.Replace('/', '\\').TrimEnd('\\');
                if (Directory.Exists(norm) && !roots.Exists(x => string.Equals(x, norm, StringComparison.OrdinalIgnoreCase)))
                    roots.Add(norm);
            };

            try
            {
                using (var k = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam"))
                    if (k != null) addRoot(k.GetValue("SteamPath") as string);
            }
            catch { }

            try
            {
                using (var k = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\WOW6432Node\Valve\Steam"))
                    if (k != null) addRoot(k.GetValue("InstallPath") as string);
            }
            catch { }

            addRoot(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "Steam"));
            addRoot(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Steam"));
            addRoot(@"C:\Steam");
            addRoot(@"D:\Steam");
            addRoot(@"E:\Steam");

            foreach (string root in new List<string>(roots))
            {
                string vdf = Path.Combine(root, @"steamapps\libraryfolders.vdf");
                if (!File.Exists(vdf)) continue;
                try
                {
                    string text = File.ReadAllText(vdf);
                    foreach (Match m in Regex.Matches(text, "\"path\"\\s+\"([^\"]+)\""))
                        addRoot(m.Groups[1].Value.Replace(@"\\", @"\"));
                }
                catch { }
            }

            foreach (string root in roots)
            {
                string gameDir = Path.Combine(root, @"steamapps\common\Steel Artery Train City Builder");
                if (FindSteelArteryExe(gameDir) != null) return gameDir;
            }
            return "";
        }

        public static string Sha256File(string path)
        {
            using (var sha = SHA256.Create())
            using (var fs = File.OpenRead(path))
            {
                byte[] hash = sha.ComputeHash(fs);
                var sb = new StringBuilder(hash.Length * 2);
                foreach (byte b in hash) sb.Append(b.ToString("x2"));
                return sb.ToString();
            }
        }

        public static bool HasOverhaulMarker(string dest)
        {
            if (string.IsNullOrWhiteSpace(dest) || !Directory.Exists(dest)) return false;
            return File.Exists(Path.Combine(dest, Program.MarkerFile))
                || File.Exists(Path.Combine(dest, "OVERHAUL_README.txt"));
        }

        static string NormalizeFullPath(string p)
        {
            return Path.GetFullPath(p).TrimEnd('\\', '/');
        }

        static void ValidateDestSafety(string dest, string steamDir, bool requireExistingMarker)
        {
            if (string.IsNullOrWhiteSpace(dest))
                throw new InvalidOperationException("Destination folder cannot be empty.");

            string fullDest = NormalizeFullPath(dest);
            string root = NormalizeFullPath(Path.GetPathRoot(fullDest));
            if (fullDest.Length <= 3 || string.Equals(fullDest, root, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("Refusing to operate on a drive root: " + dest);

            if (!string.IsNullOrWhiteSpace(steamDir))
            {
                string fullSteam = NormalizeFullPath(steamDir);
                if (string.Equals(fullDest, fullSteam, StringComparison.OrdinalIgnoreCase) ||
                    fullDest.StartsWith(fullSteam + @"\", StringComparison.OrdinalIgnoreCase))
                {
                    throw new InvalidOperationException("Refusing to install inside the original Steam installation folder: " + dest);
                }
            }

            if (Directory.Exists(fullDest))
            {
                bool hasMarker = HasOverhaulMarker(fullDest);
                bool hasEntries = Directory.GetFileSystemEntries(fullDest).Length > 0;
                if (requireExistingMarker && !hasMarker)
                {
                    throw new InvalidOperationException(
                        "Refusing to remove '" + fullDest + "' because it does not look like a Steel Artery Overhaul install (missing " + Program.MarkerFile + ").");
                }
                if (!requireExistingMarker && hasEntries && !hasMarker)
                {
                    throw new InvalidOperationException(
                        "Refusing to overwrite non-empty folder '" + fullDest + "' because it is not a prior Steel Artery Overhaul install. Pick a dedicated empty folder.");
                }
            }
        }

        static long FindZipOffset(string exePath)
        {
            byte[] sig = new byte[] { 0x50, 0x4B, 0x03, 0x04 };
            const int chunkSize = 4 * 1024 * 1024;
            byte[] buffer = new byte[chunkSize + 3];
            int carry = 0;
            long basePos = 0;
            using (var fs = File.OpenRead(exePath))
            {
                int read;
                while ((read = fs.Read(buffer, carry, chunkSize)) > 0)
                {
                    int total = carry + read;
                    for (int i = 0; i <= total - 4; i++)
                    {
                        if (buffer[i] == sig[0] && buffer[i + 1] == sig[1] && buffer[i + 2] == sig[2] && buffer[i + 3] == sig[3])
                            return basePos + i;
                    }
                    if (total >= 3)
                    {
                        buffer[0] = buffer[total - 3];
                        buffer[1] = buffer[total - 2];
                        buffer[2] = buffer[total - 1];
                        carry = 3;
                        basePos += (total - 3);
                    }
                    else
                    {
                        carry = total;
                    }
                }
            }
            return -1;
        }

        static void ExtractZipEntries(ZipArchive archive, string prefixFilter, string targetDir)
        {
            string normPrefix = string.IsNullOrEmpty(prefixFilter) ? "" : prefixFilter.Replace('\\', '/').TrimStart('/');
            foreach (var entry in archive.Entries)
            {
                string fullName = entry.FullName.Replace('\\', '/');
                if (string.IsNullOrEmpty(fullName) || fullName.EndsWith("/")) continue;
                string rel = fullName;
                if (!string.IsNullOrEmpty(normPrefix))
                {
                    if (!fullName.StartsWith(normPrefix, StringComparison.OrdinalIgnoreCase)) continue;
                    rel = fullName.Substring(normPrefix.Length);
                }
                if (string.IsNullOrEmpty(rel)) continue;
                string outPath = Path.Combine(targetDir, rel.Replace('/', '\\'));
                string outDir = Path.GetDirectoryName(outPath);
                if (!string.IsNullOrEmpty(outDir) && !Directory.Exists(outDir))
                    Directory.CreateDirectory(outDir);
                entry.ExtractToFile(outPath, true);
            }
        }

        static void CreateShortcut(string shortcutPath, string targetPath, string arguments, string workingDir, string iconPath, string description)
        {
            Type shellType = Type.GetTypeFromProgID("WScript.Shell");
            if (shellType == null) return;
            object shell = Activator.CreateInstance(shellType);
            try
            {
                string dir = Path.GetDirectoryName(shortcutPath);
                if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir)) Directory.CreateDirectory(dir);
                object sc = shellType.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { shortcutPath });
                Type scType = sc.GetType();
                scType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, sc, new object[] { targetPath });
                scType.InvokeMember("Arguments", BindingFlags.SetProperty, null, sc, new object[] { arguments });
                scType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, sc, new object[] { workingDir });
                if (!string.IsNullOrEmpty(iconPath) && File.Exists(iconPath))
                    scType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, sc, new object[] { iconPath });
                scType.InvokeMember("Description", BindingFlags.SetProperty, null, sc, new object[] { description });
                scType.InvokeMember("Save", BindingFlags.InvokeMethod, null, sc, null);
            }
            finally
            {
                try { System.Runtime.InteropServices.Marshal.FinalReleaseComObject(shell); } catch { }
            }
        }

        static string GetDesktopShortcutPath()
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Steel Artery - Overhaul.lnk");
        }

        static string GetStartMenuFolderPath()
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Steel Artery - Overhaul");
        }

        static void RegisterAddRemovePrograms(string dest, string setupCopyPath, string iconPath, string version)
        {
            try
            {
                using (var key = Registry.CurrentUser.CreateSubKey(Program.UninstallRegKey))
                {
                    if (key == null) return;
                    key.SetValue("DisplayName", "Steel Artery: Grand Rail-Empire Overhaul");
                    key.SetValue("DisplayVersion", version ?? Program.ModVersion);
                    key.SetValue("Publisher", "Steel Artery Overhaul Community");
                    key.SetValue("InstallLocation", dest);
                    key.SetValue("DisplayIcon", iconPath);
                    key.SetValue("UninstallString", "\"" + setupCopyPath + "\" --uninstall --dest \"" + dest + "\"");
                    key.SetValue("QuietUninstallString", "\"" + setupCopyPath + "\" --uninstall --quiet --dest \"" + dest + "\"");
                    key.SetValue("NoModify", 1, RegistryValueKind.DWord);
                    key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
                    key.SetValue("URLInfoAbout", "https://github.com/brabsmit/steel-artery-overhaul");
                }
            }
            catch { }
        }

        static void UnregisterAddRemovePrograms()
        {
            try { Registry.CurrentUser.DeleteSubKeyTree(Program.UninstallRegKey, false); } catch { }
        }

        public static void Install(
            string steamDir,
            string dest,
            bool createDesktop,
            bool createStartMenu,
            bool ignoreHash,
            bool verify,
            Action<string> log,
            Action<int> progress)
        {
            progress(2);
            if (string.IsNullOrWhiteSpace(steamDir))
                steamDir = DetectSteamInstallDir();

            string exePath = FindSteelArteryExe(steamDir);
            if (exePath == null)
                throw new InvalidOperationException("Steel Artery: Train City Builder was not found in '" + steamDir + "'. Select your Steam game folder.");

            log("Base game found: " + exePath);
            ValidateDestSafety(dest, steamDir, false);
            string fullDest = NormalizeFullPath(dest);

            // Load embedded payload zip
            var asm = Assembly.GetExecutingAssembly();
            using (var resStream = asm.GetManifestResourceStream(Program.PayloadResourceName))
            {
                if (resStream == null)
                    throw new InvalidOperationException("Embedded payload missing from installer executable.");

                using (var payloadZip = new ZipArchive(resStream, ZipArchiveMode.Read))
                {
                    // Parse manifest.json
                    progress(8);
                    var manifestEntry = payloadZip.GetEntry("manifest.json");
                    if (manifestEntry == null)
                        throw new InvalidOperationException("manifest.json missing in embedded payload.");

                    ModManifest manifest;
                    using (var sr = new StreamReader(manifestEntry.Open(), Encoding.UTF8))
                    {
                        var ser = new JavaScriptSerializer { MaxJsonLength = 16 * 1024 * 1024 };
                        manifest = ser.Deserialize<ModManifest>(sr.ReadToEnd());
                    }

                    string modVer = string.IsNullOrEmpty(manifest.mod_version) ? Program.ModVersion : manifest.mod_version;
                    string gameVer = string.IsNullOrEmpty(manifest.game_version) ? Program.GameVersion : manifest.game_version;
                    string loveVer = string.IsNullOrEmpty(manifest.love_version) ? "11.5" : manifest.love_version;

                    // Verify base Steam .exe hash
                    if (!string.IsNullOrEmpty(manifest.base_exe_sha256) && !ignoreHash)
                    {
                        log("Verifying Steam base game v" + gameVer + " hash ...");
                        string actualHash = Sha256File(exePath);
                        if (!string.Equals(actualHash, manifest.base_exe_sha256, StringComparison.OrdinalIgnoreCase))
                        {
                            throw new InvalidOperationException(
                                "Base .exe SHA-256 mismatch (expected v" + gameVer + "). Re-run with --ignore-hash if the base game was updated.");
                        }
                        log("Base game v" + gameVer + " verified.");
                    }

                    // Prepare destination folder (write ownership marker immediately so retries always work)
                    progress(15);
                    if (Directory.Exists(fullDest))
                    {
                        log("Replacing previous overhaul install at: " + fullDest);
                        Directory.Delete(fullDest, true);
                    }
                    Directory.CreateDirectory(fullDest);
                    File.WriteAllText(Path.Combine(fullDest, Program.MarkerFile), "Steel Artery Overhaul " + modVer + Environment.NewLine, Encoding.ASCII);

                    // Extract embedded .love from Steam .exe (or loose .love)
                    progress(22);
                    string tempLove = Path.Combine(Path.GetTempPath(), "steel-artery-extract-" + Guid.NewGuid().ToString("N") + ".zip");
                    try
                    {
                        string[] loose = Directory.GetFiles(steamDir, "*.love");
                        if (loose.Length > 0)
                        {
                            log("Copying loose .love archive ...");
                            File.Copy(loose[0], tempLove, true);
                        }
                        else
                        {
                            log("Extracting base assets from Steam .exe (never modifies Steam) ...");
                            long offset = FindZipOffset(exePath);
                            if (offset < 0)
                                throw new InvalidOperationException("Embedded .love archive not found inside Steam .exe.");
                            using (var input = File.OpenRead(exePath))
                            using (var output = File.Create(tempLove))
                            {
                                input.Seek(offset, SeekOrigin.Begin);
                                input.CopyTo(output);
                            }
                        }
                        progress(42);
                        log("Unpacking base game into " + fullDest + " ...");
                        using (var baseZip = ZipFile.OpenRead(tempLove))
                            ExtractZipEntries(baseZip, "", fullDest);
                    }
                    finally
                    {
                        try { if (File.Exists(tempLove)) File.Delete(tempLove); } catch { }
                    }

                    if (!File.Exists(Path.Combine(fullDest, "main.lua")))
                        throw new InvalidOperationException("Extraction completed but main.lua is missing.");

                    // Apply overhaul overlay
                    progress(62);
                    log("Applying overhaul overlay (" + (manifest.files != null ? manifest.files.Count : 0) + " files) ...");
                    ExtractZipEntries(payloadZip, "mod/", fullDest);

                    // Verify every overlaid file SHA-256
                    progress(72);
                    if (manifest.files != null && manifest.files.Count > 0)
                    {
                        int bad = 0;
                        foreach (var entry in manifest.files)
                        {
                            string target = Path.Combine(fullDest, entry.path.Replace('/', '\\'));
                            if (!File.Exists(target) || !string.Equals(Sha256File(target), entry.sha256, StringComparison.OrdinalIgnoreCase))
                            {
                                bad++;
                                log("  HASH MISMATCH: " + entry.path);
                            }
                        }
                        if (bad > 0)
                            throw new InvalidOperationException(bad + " overlaid file(s) failed SHA-256 verification.");
                        log("Verified all " + manifest.files.Count + " overlay files against manifest.");
                    }

                    // Install bundled LOVE 11.5 runtime
                    progress(80);
                    string runtimeDest = Path.Combine(fullDest, "runtime");
                    log("Installing LÖVE " + loveVer + " runtime ...");
                    ExtractZipEntries(payloadZip, "runtime/love-" + loveVer + "-win64/", runtimeDest);
                    string loveExe = Path.Combine(runtimeDest, "love.exe");
                    if (!File.Exists(loveExe))
                        throw new InvalidOperationException("LÖVE runtime missing after install.");

                    // Copy native pathfinding DLL from player's Steam install for full-speed C++ pathfinding
                    string nativeDll = Path.Combine(steamDir, "sa_path_native.dll");
                    if (File.Exists(nativeDll))
                    {
                        File.Copy(nativeDll, Path.Combine(runtimeDest, "sa_path_native.dll"), true);
                        File.Copy(nativeDll, Path.Combine(fullDest, "sa_path_native.dll"), true);
                        log("Enabled native C++ pathfinding (sa_path_native.dll).");
                    }

                    // Drop README, CHANGELOG, and app icon
                    var readmeEntry = payloadZip.GetEntry("README.txt");
                    if (readmeEntry != null) readmeEntry.ExtractToFile(Path.Combine(fullDest, "OVERHAUL_README.txt"), true);
                    var clEntry = payloadZip.GetEntry("CHANGELOG.txt");
                    if (clEntry != null) clEntry.ExtractToFile(Path.Combine(fullDest, "CHANGELOG.txt"), true);

                    string iconDest = Path.Combine(fullDest, "overhaul.ico");
                    var iconEntry = payloadZip.GetEntry("overhaul.ico");
                    if (iconEntry != null) iconEntry.ExtractToFile(iconDest, true);

                    // Copy self into install folder for clean Add/Remove Programs uninstall
                    string selfExe = asm.Location;
                    string setupCopy = Path.Combine(fullDest, "SteelArtery-Overhaul-Setup.exe");
                    try
                    {
                        if (!string.Equals(NormalizeFullPath(selfExe), NormalizeFullPath(setupCopy), StringComparison.OrdinalIgnoreCase))
                            File.Copy(selfExe, setupCopy, true);
                    }
                    catch { }

                    // Create Windows shortcuts (zero .bat console window!)
                    progress(90);
                    string quotedDest = "\"" + fullDest + "\"";
                    if (createDesktop)
                    {
                        CreateShortcut(GetDesktopShortcutPath(), loveExe, quotedDest, fullDest, iconDest, "Play Steel Artery: Grand Rail-Empire Overhaul");
                        log("Created Desktop shortcut.");
                    }
                    if (createStartMenu)
                    {
                        string smFolder = GetStartMenuFolderPath();
                        CreateShortcut(Path.Combine(smFolder, "Steel Artery - Overhaul.lnk"), loveExe, quotedDest, fullDest, iconDest, "Play Steel Artery: Grand Rail-Empire Overhaul");
                        CreateShortcut(Path.Combine(smFolder, "Uninstall Overhaul.lnk"), setupCopy, "--uninstall --dest " + quotedDest, fullDest, iconDest, "Uninstall Steel Artery: Grand Rail-Empire Overhaul");
                        log("Created Start Menu shortcuts.");
                    }

                    RegisterAddRemovePrograms(fullDest, setupCopy, iconDest, modVer);

                    if (verify)
                    {
                        progress(94);
                        log("Running smoke verification probe (up to 120 s) ...");
                        var psi = new ProcessStartInfo
                        {
                            FileName = loveExe,
                            Arguments = quotedDest + " --probe smoke",
                            WorkingDirectory = fullDest,
                            UseShellExecute = false,
                            CreateNoWindow = true,
                        };
                        using (var p = Process.Start(psi))
                        {
                            if (!p.WaitForExit(120000))
                            {
                                try { p.Kill(); } catch { }
                                throw new InvalidOperationException("Smoke verification timed out after 120 seconds.");
                            }
                            if (p.ExitCode != 0)
                                throw new InvalidOperationException("Smoke verification failed (exit code " + p.ExitCode + ").");
                        }
                        log("Smoke verification PASSED!");
                    }

                    progress(100);
                    log("");
                    log("Installation complete! Your Steam copy was never modified.");
                    log("Saves are stored separately in: %APPDATA%\\LOVE\\Steel Artery Train City Builder");
                }
            }
        }

        public static void Uninstall(string dest, Action<string> log, Action<int> progress)
        {
            progress(10);
            ValidateDestSafety(dest, "", true);
            string fullDest = NormalizeFullPath(dest);

            if (!Directory.Exists(fullDest))
            {
                log("Nothing to remove: '" + fullDest + "' does not exist.");
                progress(100);
                return;
            }

            // Remove shortcuts & Add/Remove Programs registration
            try { string d = GetDesktopShortcutPath(); if (File.Exists(d)) File.Delete(d); } catch { }
            try { string sm = GetStartMenuFolderPath(); if (Directory.Exists(sm)) Directory.Delete(sm, true); } catch { }
            UnregisterAddRemovePrograms();
            progress(45);

            // If uninstalling from the copy living INSIDE fullDest, delete everything else and self-delete cleanly.
            string selfExe = NormalizeFullPath(Assembly.GetExecutingAssembly().Location);
            bool runningInsideDest = selfExe.StartsWith(fullDest + @"\", StringComparison.OrdinalIgnoreCase);

            if (runningInsideDest)
            {
                foreach (string dir in Directory.GetDirectories(fullDest))
                {
                    try { Directory.Delete(dir, true); } catch { }
                }
                foreach (string f in Directory.GetFiles(fullDest))
                {
                    if (string.Equals(NormalizeFullPath(f), selfExe, StringComparison.OrdinalIgnoreCase)) continue;
                    try { File.Delete(f); } catch { }
                }
                // Schedule removal of self + empty folder right after exit
                Process.Start(new ProcessStartInfo
                {
                    FileName = "cmd.exe",
                    Arguments = "/C ping 127.0.0.1 -n 3 > nul & rd /s /q \"" + fullDest + "\"",
                    CreateNoWindow = true,
                    WindowStyle = ProcessWindowStyle.Hidden,
                    UseShellExecute = false,
                });
            }
            else
            {
                Directory.Delete(fullDest, true);
            }

            progress(100);
            log("Uninstalled Steel Artery Overhaul from: " + fullDest);
            log("Your Steam installation and save files were not touched.");
        }

        public static void OpenSaveFolder()
        {
            string saveDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                @"LOVE\Steel Artery Train City Builder");
            if (!Directory.Exists(saveDir)) Directory.CreateDirectory(saveDir);
            Process.Start(new ProcessStartInfo { FileName = saveDir, UseShellExecute = true });
        }

        public static string CheckLatestRelease(out string releaseUrl)
        {
            releaseUrl = Program.RepoUrl + "/releases/latest";
            ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072 | SecurityProtocolType.Tls12;
            var req = (HttpWebRequest)WebRequest.Create(Program.ReleasesApiUrl);
            req.UserAgent = "SteelArteryOverhaulSetup/" + Program.ModVersion;
            req.Accept = "application/vnd.github+json";
            req.Timeout = 10000;
            using (var resp = (HttpWebResponse)req.GetResponse())
            using (var sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
            {
                var ser = new JavaScriptSerializer();
                var data = ser.Deserialize<Dictionary<string, object>>(sr.ReadToEnd());
                string tag = data != null && data.ContainsKey("tag_name") ? Convert.ToString(data["tag_name"]) : "";
                if (data != null && data.ContainsKey("html_url"))
                    releaseUrl = Convert.ToString(data["html_url"]);
                return tag.TrimStart('v', 'V');
            }
        }

        public static void LaunchOverhaul(string dest)
        {
            string fullDest = NormalizeFullPath(dest);
            string loveExe = Path.Combine(fullDest, @"runtime\love.exe");
            if (!File.Exists(loveExe))
                throw new InvalidOperationException("Overhaul is not installed at: " + fullDest);
            Process.Start(new ProcessStartInfo
            {
                FileName = loveExe,
                Arguments = "\"" + fullDest + "\"",
                WorkingDirectory = fullDest,
                UseShellExecute = false,
            });
        }
    }

    sealed class InstallerForm : Form
    {
        readonly TextBox txtSteam;
        readonly TextBox txtDest;
        readonly Label lblSteamStatus;
        readonly CheckBox chkDesktop;
        readonly CheckBox chkStartMenu;
        readonly CheckBox chkVerify;
        readonly ProgressBar progressBar;
        readonly TextBox txtLog;
        readonly Button btnInstall;
        readonly Button btnUninstall;
        readonly Button btnLaunch;
        readonly Button btnBrowseSteam;
        readonly Button btnBrowseDest;

        public InstallerForm(CliOptions opts)
        {
            Text = "Steel Artery: Grand Rail-Empire Overhaul v" + Program.ModVersion + " Setup";
            Size = new Size(650, 610);
            MinimumSize = new Size(620, 570);
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            BackColor = Color.FromArgb(26, 29, 36);
            ForeColor = Color.FromArgb(236, 232, 224);
            Font = new Font("Segoe UI", 9.5f);

            try
            {
                Icon = Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location);
            }
            catch { }

            // Steampunk banner header with embedded artwork
            var header = new Panel
            {
                Dock = DockStyle.Top,
                Height = 116,
                BackColor = Color.FromArgb(18, 20, 26),
            };
            Image bannerImg = null;
            try
            {
                using (var bs = Assembly.GetExecutingAssembly().GetManifestResourceStream(Program.BannerResourceName))
                {
                    if (bs != null) bannerImg = Image.FromStream(bs);
                }
            }
            catch { }
            header.Paint += (s, e) =>
            {
                if (bannerImg != null)
                {
                    e.Graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    float scale = Math.Max((float)header.Width / bannerImg.Width, (float)header.Height / bannerImg.Height);
                    int dw = (int)(bannerImg.Width * scale);
                    int dh = (int)(bannerImg.Height * scale);
                    e.Graphics.DrawImage(bannerImg, (header.Width - dw) / 2, (header.Height - dh) / 2, dw, dh);
                }
                using (var br = new LinearGradientBrush(new Rectangle(0, 0, header.Width, header.Height),
                    Color.FromArgb(205, 16, 18, 24), Color.FromArgb(140, 16, 18, 24), LinearGradientMode.Horizontal))
                {
                    e.Graphics.FillRectangle(br, 0, 0, header.Width, header.Height);
                }
            };
            var accent = new Panel { Dock = DockStyle.Bottom, Height = 3, BackColor = Color.FromArgb(217, 138, 43) };
            header.Controls.Add(accent);

            var lblTitle = new Label
            {
                Text = "Steel Artery: Grand Rail-Empire Overhaul  v" + Program.ModVersion,
                Font = new Font("Segoe UI Semibold", 13.5f, FontStyle.Bold),
                ForeColor = Color.FromArgb(250, 212, 128),
                BackColor = Color.Transparent,
                AutoSize = true,
                Location = new Point(18, 24)
            };
            var lblSub = new Label
            {
                Text = "Standalone installer for Steam v" + Program.GameVersion + "  •  Your original Steam copy is never modified.",
                Font = new Font("Segoe UI", 9f),
                ForeColor = Color.FromArgb(222, 226, 232),
                BackColor = Color.Transparent,
                AutoSize = true,
                Location = new Point(19, 55)
            };
            var lblOpenSource = new Label
            {
                Text = "Open-source (MIT) • github.com/brabsmit/steel-artery-overhaul",
                Font = new Font("Segoe UI", 8.25f),
                ForeColor = Color.FromArgb(186, 198, 214),
                BackColor = Color.Transparent,
                AutoSize = true,
                Location = new Point(19, 79)
            };
            header.Controls.Add(lblTitle);
            header.Controls.Add(lblSub);
            header.Controls.Add(lblOpenSource);
            Controls.Add(header);

            int y = 130;
            var lblSteam = new Label { Text = "Steam Game Folder (Steel Artery: Train City Builder):", Location = new Point(18, y), AutoSize = true };
            Controls.Add(lblSteam);
            y += 22;

            txtSteam = new TextBox
            {
                Location = new Point(18, y),
                Width = 498,
                BackColor = Color.FromArgb(38, 42, 52),
                ForeColor = Color.White,
                BorderStyle = BorderStyle.FixedSingle,
                Text = string.IsNullOrWhiteSpace(opts.SteamPath) ? InstallerEngine.DetectSteamInstallDir() : opts.SteamPath
            };
            txtSteam.TextChanged += (s, e) => UpdateButtons();
            Controls.Add(txtSteam);

            btnBrowseSteam = MakeFlatButton("Browse...", new Point(524, y - 1), new Size(86, 25), Color.FromArgb(55, 62, 76));
            btnBrowseSteam.Click += (s, e) => BrowseFolder(txtSteam, "Select your Steam 'Steel Artery Train City Builder' folder");
            Controls.Add(btnBrowseSteam);
            y += 26;

            lblSteamStatus = new Label { Location = new Point(18, y), AutoSize = true, Font = new Font("Segoe UI", 8.5f) };
            Controls.Add(lblSteamStatus);
            y += 24;

            var lblDest = new Label { Text = "Overhaul Install Folder (separate from Steam):", Location = new Point(18, y), AutoSize = true };
            Controls.Add(lblDest);
            y += 22;

            txtDest = new TextBox
            {
                Location = new Point(18, y),
                Width = 498,
                BackColor = Color.FromArgb(38, 42, 52),
                ForeColor = Color.White,
                BorderStyle = BorderStyle.FixedSingle,
                Text = opts.Dest
            };
            txtDest.TextChanged += (s, e) => UpdateButtons();
            Controls.Add(txtDest);

            btnBrowseDest = MakeFlatButton("Browse...", new Point(524, y - 1), new Size(86, 25), Color.FromArgb(55, 62, 76));
            btnBrowseDest.Click += (s, e) => BrowseFolder(txtDest, "Choose a dedicated folder for Steel Artery Overhaul");
            Controls.Add(btnBrowseDest);
            y += 32;

            chkDesktop = new CheckBox { Text = "Create Desktop shortcut", Checked = opts.CreateDesktopShortcut, Location = new Point(18, y), AutoSize = true };
            chkStartMenu = new CheckBox { Text = "Create Start Menu shortcut", Checked = opts.CreateStartMenuShortcut, Location = new Point(200, y), AutoSize = true };
            chkVerify = new CheckBox { Text = "Run smoke test after install", Checked = opts.Verify, Location = new Point(400, y), AutoSize = true };
            Controls.Add(chkDesktop);
            Controls.Add(chkStartMenu);
            Controls.Add(chkVerify);
            y += 30;

            progressBar = new ProgressBar { Location = new Point(18, y), Width = 592, Height = 18, Minimum = 0, Maximum = 100 };
            Controls.Add(progressBar);
            y += 26;

            txtLog = new TextBox
            {
                Location = new Point(18, y),
                Size = new Size(592, 162),
                Multiline = true,
                ReadOnly = true,
                ScrollBars = ScrollBars.Vertical,
                BackColor = Color.FromArgb(16, 18, 23),
                ForeColor = Color.FromArgb(205, 214, 224),
                Font = new Font("Consolas", 8.5f),
                BorderStyle = BorderStyle.FixedSingle,
                Text = "Ready. Click Install to create your standalone Steel Artery Overhaul copy." + Environment.NewLine
            };
            Controls.Add(txtLog);
            y += 176;

            btnUninstall = MakeFlatButton("Uninstall", new Point(18, y), new Size(115, 34), Color.FromArgb(120, 48, 48));
            btnUninstall.Click += async (s, e) => await DoUninstallAsync();
            Controls.Add(btnUninstall);

            btnLaunch = MakeFlatButton("Launch Overhaul", new Point(316, y), new Size(142, 34), Color.FromArgb(46, 125, 72));
            btnLaunch.Click += (s, e) =>
            {
                try
                {
                    InstallerEngine.LaunchOverhaul(txtDest.Text.Trim());
                    Close();
                }
                catch (Exception ex) { MessageBox.Show(this, ex.Message, "Launch Failed", MessageBoxButtons.OK, MessageBoxIcon.Error); }
            };
            Controls.Add(btnLaunch);

            btnInstall = MakeFlatButton("Install / Update", new Point(468, y), new Size(142, 34), Color.FromArgb(202, 126, 36));
            btnInstall.Font = new Font("Segoe UI Semibold", 9.5f, FontStyle.Bold);
            btnInstall.Click += async (s, e) => await DoInstallAsync(opts.IgnoreHash);
            Controls.Add(btnInstall);

            y += 42;
            var lnkSaves = new LinkLabel { Text = "Open Save & Crash Log Folder", Location = new Point(18, y), AutoSize = true, LinkColor = Color.FromArgb(148, 196, 245) };
            lnkSaves.LinkClicked += (s, e) => { try { InstallerEngine.OpenSaveFolder(); } catch { } };
            Controls.Add(lnkSaves);

            var lnkUpdates = new LinkLabel { Text = "Check for Updates", Location = new Point(225, y), AutoSize = true, LinkColor = Color.FromArgb(245, 202, 118) };
            lnkUpdates.LinkClicked += async (s, e) => await DoCheckUpdatesAsync();
            Controls.Add(lnkUpdates);

            var lnkRepo = new LinkLabel { Text = "GitHub Repo & Issues", Location = new Point(478, y), AutoSize = true, LinkColor = Color.FromArgb(148, 196, 245) };
            lnkRepo.LinkClicked += (s, e) => { try { Process.Start(new ProcessStartInfo { FileName = Program.RepoUrl, UseShellExecute = true }); } catch { } };
            Controls.Add(lnkRepo);

            UpdateButtons();

            if (opts.Uninstall)
            {
                Shown += async (s, e) => await DoUninstallAsync();
            }
        }

        static Button MakeFlatButton(string text, Point loc, Size size, Color bg)
        {
            var b = new Button
            {
                Text = text,
                Location = loc,
                Size = size,
                FlatStyle = FlatStyle.Flat,
                BackColor = bg,
                ForeColor = Color.White,
                Cursor = Cursors.Hand
            };
            b.FlatAppearance.BorderSize = 0;
            return b;
        }

        void BrowseFolder(TextBox target, string desc)
        {
            using (var dlg = new FolderBrowserDialog { Description = desc, SelectedPath = Directory.Exists(target.Text) ? target.Text : "" })
            {
                if (dlg.ShowDialog(this) == DialogResult.OK)
                    target.Text = dlg.SelectedPath;
            }
        }

        void AppendLog(string line)
        {
            if (InvokeRequired) { BeginInvoke(new Action<string>(AppendLog), line); return; }
            txtLog.AppendText(line + Environment.NewLine);
        }

        void SetProgress(int val)
        {
            if (InvokeRequired) { BeginInvoke(new Action<int>(SetProgress), val); return; }
            progressBar.Value = Math.Max(0, Math.Min(100, val));
        }

        void SetBusy(bool busy)
        {
            btnInstall.Enabled = !busy;
            btnUninstall.Enabled = !busy;
            btnLaunch.Enabled = !busy;
            btnBrowseSteam.Enabled = !busy;
            btnBrowseDest.Enabled = !busy;
            txtSteam.Enabled = !busy;
            txtDest.Enabled = !busy;
            chkDesktop.Enabled = !busy;
            chkStartMenu.Enabled = !busy;
            chkVerify.Enabled = !busy;
            if (!busy) UpdateButtons();
        }

        void UpdateButtons()
        {
            string steamExe = InstallerEngine.FindSteelArteryExe(txtSteam.Text.Trim());
            if (steamExe != null)
            {
                lblSteamStatus.Text = "Steam installation detected.";
                lblSteamStatus.ForeColor = Color.FromArgb(120, 214, 142);
                btnInstall.Enabled = true;
            }
            else
            {
                lblSteamStatus.Text = "Steam copy not found yet — click Browse to locate Steel Artery Train City Builder.";
                lblSteamStatus.ForeColor = Color.FromArgb(245, 166, 108);
                btnInstall.Enabled = false;
            }

            bool installed = InstallerEngine.HasOverhaulMarker(txtDest.Text.Trim())
                && File.Exists(Path.Combine(txtDest.Text.Trim(), @"runtime\love.exe"));
            btnUninstall.Enabled = InstallerEngine.HasOverhaulMarker(txtDest.Text.Trim());
            btnLaunch.Enabled = installed;
            btnInstall.Text = installed ? "Update / Reinstall" : "Install Overhaul";
        }

        async Task DoInstallAsync(bool ignoreHash)
        {
            txtLog.Clear();
            SetProgress(0);
            SetBusy(true);
            string steam = txtSteam.Text.Trim();
            string dest = txtDest.Text.Trim();
            bool desk = chkDesktop.Checked;
            bool sm = chkStartMenu.Checked;
            bool verify = chkVerify.Checked;
            try
            {
                await Task.Run(() => InstallerEngine.Install(steam, dest, desk, sm, ignoreHash, verify, AppendLog, SetProgress));
                MessageBox.Show(this, "Steel Artery: Grand Rail-Empire Overhaul v" + Program.ModVersion + " is installed!\n\nClick 'Launch Overhaul' to play.", "Install Complete", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            catch (Exception ex)
            {
                AppendLog("ERROR: " + ex.Message);
                MessageBox.Show(this, ex.Message, "Install Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            finally
            {
                SetBusy(false);
            }
        }

        async Task DoCheckUpdatesAsync()
        {
            AppendLog("Checking GitHub for newer releases ...");
            try
            {
                string url = Program.RepoUrl + "/releases/latest";
                string latest = await Task.Run(() => InstallerEngine.CheckLatestRelease(out url));
                if (string.IsNullOrEmpty(latest))
                {
                    AppendLog("Could not determine latest version.");
                    return;
                }
                if (string.Equals(latest, Program.ModVersion, StringComparison.OrdinalIgnoreCase))
                {
                    AppendLog("You are running the latest version (v" + Program.ModVersion + ").");
                    MessageBox.Show(this, "You already have the latest version (v" + Program.ModVersion + ")!", "Up to Date", MessageBoxButtons.OK, MessageBoxIcon.Information);
                }
                else
                {
                    AppendLog("Newer release available: v" + latest + " (" + url + ")");
                    if (MessageBox.Show(this, "A newer version (v" + latest + ") is available on GitHub!\n\nOpen the download page now?", "Update Available", MessageBoxButtons.YesNo, MessageBoxIcon.Information) == DialogResult.Yes)
                    {
                        Process.Start(new ProcessStartInfo { FileName = url, UseShellExecute = true });
                    }
                }
            }
            catch (Exception ex)
            {
                AppendLog("Update check failed: " + ex.Message);
            }
        }

        async Task DoUninstallAsync()
        {
            string dest = txtDest.Text.Trim();
            if (!InstallerEngine.HasOverhaulMarker(dest))
            {
                MessageBox.Show(this, "No Steel Artery Overhaul installation found at:\n" + dest, "Nothing to Uninstall", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            var ans = MessageBox.Show(this,
                "Remove Steel Artery Overhaul from:\n" + dest + "\n\nYour original Steam installation and save files will NOT be touched.",
                "Confirm Uninstall", MessageBoxButtons.YesNo, MessageBoxIcon.Question);
            if (ans != DialogResult.Yes) return;

            txtLog.Clear();
            SetProgress(0);
            SetBusy(true);
            try
            {
                await Task.Run(() => InstallerEngine.Uninstall(dest, AppendLog, SetProgress));
                MessageBox.Show(this, "Steel Artery Overhaul has been cleanly uninstalled.", "Uninstall Complete", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            catch (Exception ex)
            {
                AppendLog("ERROR: " + ex.Message);
                MessageBox.Show(this, ex.Message, "Uninstall Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            finally
            {
                SetBusy(false);
            }
        }
    }
}
