// TwinSession: standalone Windows child-session (desktop clone) launcher.
// Extracted from BetterGI (open source, MIT) native calls:
//   WTSEnableChildSessions + MsRdpClient10 ActiveX ConnectToChildSession.
// No BetterGI dependency. Commands: status | enable | connect | logoff.
// Compiled with legacy csc (C# 5): no out-var / ?. / ?? throw / is null / using var.
using System;
using System.ComponentModel;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace TwinSession
{
    internal static class Native
    {
        private const uint NoChildSessionId = uint.MaxValue;

        [DllImport("wtsapi32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool WTSEnableChildSessions(
            [MarshalAs(UnmanagedType.Bool)] bool enable);

        [DllImport("wtsapi32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool WTSIsChildSessionsEnabled(
            [MarshalAs(UnmanagedType.Bool)] out bool enabled);

        [DllImport("wtsapi32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool WTSGetChildSessionId(out uint sessionId);

        [DllImport("wtsapi32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool WTSLogoffSession(
            IntPtr serverHandle, uint sessionId,
            [MarshalAs(UnmanagedType.Bool)] bool wait);

        public static bool Enable()
        {
            if (!WTSEnableChildSessions(true))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error(), "WTSEnableChildSessions failed");
            }
            return true;
        }

        public static bool IsEnabled()
        {
            bool enabled;
            if (!WTSIsChildSessionsEnabled(out enabled))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error(), "WTSIsChildSessionsEnabled failed");
            }
            return enabled;
        }

        // Returns null when no child session exists.
        public static uint? ChildSessionId()
        {
            uint sessionId;
            if (!WTSGetChildSessionId(out sessionId))
            {
                var err = Marshal.GetLastWin32Error();
                if (err == 1168) return null; // ERROR_NOT_FOUND
                throw new Win32Exception(err, "WTSGetChildSessionId failed");
            }
            return sessionId == NoChildSessionId ? (uint?)null : sessionId;
        }

        public static uint? Logoff()
        {
            var sid = ChildSessionId();
            if (sid == null) return null;
            if (!WTSLogoffSession(IntPtr.Zero, sid.Value, true))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error(), "WTSLogoffSession failed");
            }
            return sid;
        }
    }

    // IMsRdpExtendedSettings from MsTscAx (BetterGI RdpActiveXHost.cs:1005).
    [ComImport]
    [Guid("302D8188-0052-4807-806A-362B628F9AC5")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMsRdpExtendedSettings
    {
        void set_Property(
            [In, MarshalAs(UnmanagedType.BStr)] string propertyName,
            [In, MarshalAs(UnmanagedType.Struct)] ref object value);

        [return: MarshalAs(UnmanagedType.Struct)]
        object get_Property([In, MarshalAs(UnmanagedType.BStr)] string propertyName);
    }

    // AxHost wrapper for MsRdpClient10 (CLSID from BetterGI RdpActiveXHost.cs:15).
    internal sealed class RdpHost : AxHost
    {
        private const string RdpClientClsid = "A0C63C30-F08D-4AB4-907C-34905D770C7D";

        public RdpHost() : base(RdpClientClsid)
        {
            Dock = DockStyle.Fill;
        }

        public object Ocx
        {
            get
            {
                // Reading Handle forces creation even when the host is not visible.
                var h = Handle;
                var ocx = GetOcx();
                if (ocx == null) throw new InvalidOperationException("RDP ActiveX not initialized");
                return ocx;
            }
        }
    }

    internal static class Com
    {
        public static object Get(object target, string name)
        {
            return target.GetType().InvokeMember(
                name, BindingFlags.GetProperty, null, target, null, CultureInfo.InvariantCulture);
        }

        public static void Set(object target, string name, object value)
        {
            target.GetType().InvokeMember(
                name, BindingFlags.SetProperty, null, target, new[] { value }, CultureInfo.InvariantCulture);
        }

        public static object Call(object target, string name, params object[] args)
        {
            return target.GetType().InvokeMember(
                name, BindingFlags.InvokeMethod, null, target, args, CultureInfo.InvariantCulture);
        }

        public static int Connected(object ocx)
        {
            var v = Get(ocx, "Connected");
            return v == null ? 0 : Convert.ToInt32(v, CultureInfo.InvariantCulture);
        }
    }

    internal static class Program
    {
        private static readonly string LogPath = Path.Combine(
            AppContext.BaseDirectory, "twinsession.log");
        private static System.Windows.Forms.Timer _poll;
        private static RdpHost _host;
        private static object _ocx;
        private static int _ticks;
        private static bool _ready;

        private static void Log(string line)
        {
            var text = DateTime.Now.ToString("HH:mm:ss", CultureInfo.InvariantCulture) + " " + line;
            lock (LogPath)
            {
                try { File.AppendAllText(LogPath, text + Environment.NewLine); }
                catch { /* best effort */ }
            }
        }

        [STAThread]
        private static int Main(string[] args)
        {
            var cmd = args.Length > 0 ? args[0].ToLowerInvariant() : "status";
            try
            {
                Log("=== START cmd=" + cmd + " pid=" + Process.GetCurrentProcess().Id +
                    " admin=" + IsAdmin() + " session=" + ProcessSessionId());
                switch (cmd)
                {
                    case "status":
                        DoStatus();
                        return 0;
                    case "enable":
                        Native.Enable();
                        DoStatus();
                        return 0;
                    case "logoff":
                        var removed = Native.Logoff();
                        Log("LOGOFF sid=" + (removed == null ? "none" : removed.ToString()));
                        return 0;
                    case "connect":
                        return DoConnect();
                    default:
                        Log("UNKNOWN cmd=" + cmd);
                        return 2;
                }
            }
            catch (Exception ex)
            {
                Log("ERROR " + ex.GetType().Name + ": " + ex.Message);
                return 1;
            }
        }

        private static void DoStatus()
        {
            var enabled = Native.IsEnabled();
            var sid = Native.ChildSessionId();
            Log("STATUS enabled=" + enabled + " childSid=" + (sid == null ? "none" : sid.ToString()) +
                " activeConsole=" + WtsActiveConsole());
            Console.WriteLine("enabled=" + enabled + " childSid=" + (sid == null ? "none" : sid.ToString()));
        }

        private static int DoConnect()
        {
            Native.Enable();
            Log("ENABLE ok");

            // Hidden host form: create ActiveX window but never show it -> no foreground steal.
            var form = new Form
            {
                ShowInTaskbar = false,
                StartPosition = FormStartPosition.Manual,
                Location = new System.Drawing.Point(-32000, -32000),
                Size = new System.Drawing.Size(1, 1),
                FormBorderStyle = FormBorderStyle.None,
            };

            _host = new RdpHost();
            form.Controls.Add(_host);
            form.CreateControl();

            _ocx = _host.Ocx;
            Log("OCX created");

            Com.Set(_ocx, "Server", "localhost");
            Com.Set(_ocx, "DesktopWidth", 1920);
            Com.Set(_ocx, "DesktopHeight", 1080);
            Com.Set(_ocx, "ColorDepth", 32);
            Com.Set(_ocx, "ConnectingText", "TwinSession connecting...");
            Com.Set(_ocx, "DisconnectedText", "TwinSession disconnected");

            var secured = Com.Get(_ocx, "SecuredSettings2");
            if (secured == null) throw new COMException("No SecuredSettings2");
            Com.Set(secured, "KeyboardHookMode", 1); // send system shortcuts to remote

            var advanced = Com.Get(_ocx, "AdvancedSettings7");
            if (advanced == null) throw new COMException("No AdvancedSettings7");
            Com.Set(advanced, "RDPPort", 3389);
            Com.Set(advanced, "EnableCredSspSupport", true);
            Com.Set(advanced, "EnableWindowsKey", 1);
            Com.Set(advanced, "SmartSizing", true);

            var ext = (IMsRdpExtendedSettings)_ocx;
            object flag = true;
            ext.set_Property("ConnectToChildSession", ref flag);
            Log("EXT ConnectToChildSession=true");

            Com.Call(_ocx, "Connect");
            Log("CONNECT called");

            _poll = new System.Windows.Forms.Timer { Interval = 500 };
            _poll.Tick += OnPoll;
            _poll.Start();

            // Message loop must run for ActiveX to complete the connection.
            Application.Run();
            Log("LOOP exit ready=" + _ready);
            return _ready ? 0 : 3;
        }

        private static void OnPoll(object sender, EventArgs e)
        {
            _ticks++;
            try
            {
                var sid = Native.ChildSessionId();
                var connected = _ocx == null ? 0 : Com.Connected(_ocx);
                if (!_ready && _ticks % 4 == 0) // ~2s, only before READY
                {
                    Log("POLL connected=" + connected + " childSid=" + (sid == null ? "none" : sid.ToString()));
                }
                if (_ready && _ticks % 60 == 0) // ~30s heartbeat while staying alive
                {
                    Log("ALIVE connected=" + connected + " childSid=" + (sid == null ? "none" : sid.ToString()));
                }

                if (!_ready && connected == 1 && sid != null)
                {
                    // Give the RDP logon a few seconds to settle (cmdkey cached creds).
                    if (_ticks >= 8)
                    {
                        _ready = true;
                        Log("READY childSid=" + sid + " connected=" + connected);
                        Console.WriteLine("READY sid=" + sid);
                    }
                }

                // No timeout: the process must stay alive to keep the RDP ActiveX
                // connection (and thus the child session) alive. Exit only on disconnect.
                if (_ready && connected != 1)
                {
                    Log("DISCONNECTED connected=" + connected + " childSid=" + (sid == null ? "none" : sid.ToString()));
                    Application.ExitThread();
                }
                // Safety timeout only if never connected after ~120s.
                if (!_ready && _ticks > 240)
                {
                    Log("CONNECT-TIMEOUT connected=" + connected + " childSid=" + (sid == null ? "none" : sid.ToString()));
                    Application.ExitThread();
                }
            }
            catch (Exception ex)
            {
                Log("POLL ERROR " + ex.GetType().Name + ": " + ex.Message);
            }
        }

        private static bool IsAdmin()
        {
            using (var identity = System.Security.Principal.WindowsIdentity.GetCurrent())
            {
                var principal = new System.Security.Principal.WindowsPrincipal(identity);
                return principal.IsInRole(System.Security.Principal.WindowsBuiltInRole.Administrator);
            }
        }

        private static int ProcessSessionId()
        {
            return Process.GetCurrentProcess().SessionId;
        }

        [DllImport("kernel32.dll")]
        private static extern int WTSGetActiveConsoleSessionId();

        private static int WtsActiveConsole()
        {
            try { return WTSGetActiveConsoleSessionId(); }
            catch { return -1; }
        }
    }
}
