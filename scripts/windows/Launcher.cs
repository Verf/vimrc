using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

internal static class Launcher
{
    private const int StartupTimeout = 15000;
    private const int RpcTimeout = 5000;

    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            var home = AppDomain.CurrentDomain.BaseDirectory;
            var settings = File.ReadAllLines(Path.Combine(home, "launcher.conf"));
            Guid id;
            if (settings.Length != 3 || !Guid.TryParseExact(settings[0], "N", out id))
                throw new InvalidOperationException("Invalid launcher settings. Run install.ps1 again.");

            var nvim = settings[1];
            var rio = settings[2];
            var client = Path.Combine(home, "client.lua");
            var session = Process.GetCurrentProcess().SessionId.ToString(CultureInfo.InvariantCulture);
            var instance = id.ToString("N") + "-" + session;
            var pipe = @"\\.\pipe\NeovimRio-" + instance;
            var title = "Neovim (Rio) - " + instance;
            var paths = Array.ConvertAll(args, Path.GetFullPath);
            foreach (var path in paths)
                if (!File.Exists(path)) throw new FileNotFoundException("File not found: " + path);

            using (var mutex = new Mutex(false, @"Local\NeovimRio-" + instance))
            {
                try
                {
                    if (!mutex.WaitOne(StartupTimeout + RpcTimeout))
                        throw new TimeoutException("Another Neovim launch is still in progress.");
                }
                catch (AbandonedMutexException) { }

                try
                {
                    if (PipeExists(pipe) || FindWindow(title) != IntPtr.Zero)
                    {
                        Request(nvim, client, pipe, instance, paths, null);
                    }
                    else
                    {
                        var directory = paths.Length == 0
                            ? Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)
                            : Path.GetDirectoryName(paths[0]);
                        var editor = new List<string> { nvim, "--listen", pipe };
                        if (paths.Length > 1) editor.Add("-p");
                        editor.Add("--");
                        editor.AddRange(paths);

                        // Rio Windows 会把 -e 的参数直接拼成 ConPTY 的命令行，不保留 argv 边界。
                        var start = StartInfo(rio, new[] { "--title", title, "-w", directory, "-e", CommandLine(editor) });
                        start.EnvironmentVariables.Remove("NVIM");
                        start.EnvironmentVariables["NVIM_RIO_INSTANCE"] = instance;
                        // 首批文件由 Neovim 自己打开，只等待服务就绪，不重复发送。
                        using (var process = Process.Start(start))
                            Request(nvim, client, pipe, instance, new string[0], process);
                    }
                }
                finally { mutex.ReleaseMutex(); }
            }

            FocusWindow(title);
            return 0;
        }
        catch (Exception error)
        {
            MessageBoxW(IntPtr.Zero, error.Message, "Neovim (Rio)", 0x10);
            return 1;
        }
    }

    private static void Request(string nvim, string client, string pipe, string instance, string[] paths, Process rio)
    {
        var timer = Stopwatch.StartNew();
        while (timer.ElapsedMilliseconds < StartupTimeout)
        {
            if (PipeExists(pipe))
            {
                var arguments = new List<string> { "--headless", "-u", "NONE", "-i", "NONE", "-l", client, pipe, instance };
                arguments.AddRange(paths);
                var start = StartInfo(nvim, arguments);
                start.CreateNoWindow = true;
                start.RedirectStandardError = true;
                start.StandardErrorEncoding = Encoding.UTF8;
                using (var process = Process.Start(start))
                {
                    var stderr = process.StandardError.ReadToEndAsync();
                    var remaining = (int)(StartupTimeout - timer.ElapsedMilliseconds);
                    if (!process.WaitForExit(Math.Max(0, Math.Min(RpcTimeout, remaining))))
                    {
                        // 只终止客户端，不关闭编辑器，也不自动重发可能已执行的请求。
                        try { process.Kill(); }
                        catch (InvalidOperationException) { }
                        throw new TimeoutException("Neovim did not answer. Check its Rio window for a prompt.");
                    }

                    switch (process.ExitCode)
                    {
                        case 0: return;
                        case 10: // 管道尚未接受连接。
                        case 11: break; // 编辑器还未准备好，未打开文件。
                        case 12: throw new InvalidOperationException("The pipe does not belong to this Rio instance.");
                        default:
                            var detail = stderr.Wait(100) ? stderr.Result.Trim() : String.Empty;
                            throw new InvalidOperationException("Neovim RPC failed (exit " + process.ExitCode + ")." +
                                (detail.Length == 0 ? String.Empty : "\n" + detail));
                    }
                }
            }
            if (rio != null && rio.HasExited)
                throw new InvalidOperationException("Rio exited before Neovim was ready (exit " + rio.ExitCode + ").");
            Thread.Sleep(120);
        }
        throw new TimeoutException("Neovim did not become ready. Check its Rio window for a prompt.");
    }

    private static ProcessStartInfo StartInfo(string executable, IEnumerable<string> arguments)
    {
        return new ProcessStartInfo
        {
            FileName = executable,
            Arguments = CommandLine(arguments),
            UseShellExecute = false
        };
    }

    private static string CommandLine(IEnumerable<string> arguments)
    {
        return String.Join(" ", new List<string>(arguments).ConvertAll(Quote));
    }

    // Windows argv：引号前及末尾的反斜杠需要翻倍。不要经过 cmd 或环境变量展开。
    private static string Quote(string value)
    {
        var quoted = new StringBuilder("\"");
        int slashes = 0;
        foreach (char ch in value)
        {
            if (ch == '\\') { slashes++; continue; }
            quoted.Append('\\', ch == '"' ? slashes * 2 + 1 : slashes);
            quoted.Append(ch);
            slashes = 0;
        }
        return quoted.Append('\\', slashes * 2).Append('"').ToString();
    }

    private static bool PipeExists(string pipe)
    {
        // 只有 ERROR_FILE_NOT_FOUND 表示不存在，忙碌或无权限时不能另起实例。
        return WaitNamedPipeW(pipe, 1) || Marshal.GetLastWin32Error() != 2;
    }

    private static IntPtr FindWindow(string title, bool requireUnique = false)
    {
        var found = IntPtr.Zero;
        var text = new StringBuilder(title.Length + 2);
        EnumWindows(delegate(IntPtr window, IntPtr unused)
        {
            if (GetWindowTextW(window, text, text.Capacity) == title.Length && text.ToString() == title)
            {
                uint pid;
                GetWindowThreadProcessId(window, out pid);
                try
                {
                    using (var process = Process.GetProcessById((int)pid))
                        if (String.Equals(process.ProcessName, "rio", StringComparison.OrdinalIgnoreCase))
                        {
                            if (found != IntPtr.Zero)
                            {
                                // Rio 在同一进程中新建窗口时可能继承固定标题，不猜目标。
                                found = IntPtr.Zero;
                                return false;
                            }
                            found = window;
                            return requireUnique;
                        }
                }
                catch (ArgumentException) { }
                catch (InvalidOperationException) { }
                catch (Win32Exception) { }
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    private static void FocusWindow(string title)
    {
        var window = FindWindow(title, requireUnique: true);
        if (window == IntPtr.Zero) return;
        if (IsIconic(window)) ShowWindowAsync(window, 9); // SW_RESTORE
        if (!SetForegroundWindow(window)) FlashWindow(window, true);
    }

    private delegate bool WindowCallback(IntPtr window, IntPtr data);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    private static extern bool WaitNamedPipeW(string name, uint milliseconds);
    [DllImport("user32.dll")]
    private static extern bool EnumWindows(WindowCallback callback, IntPtr data);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int GetWindowTextW(IntPtr window, StringBuilder text, int capacity);
    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")]
    private static extern bool ShowWindowAsync(IntPtr window, int command);
    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")]
    private static extern bool FlashWindow(IntPtr window, bool invert);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int MessageBoxW(IntPtr window, string message, string caption, uint type);
}
