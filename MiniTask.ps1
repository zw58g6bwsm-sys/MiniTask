# ============================================================
#  MiniTask - grabador y reproductor de macros (estilo TinyTask)
#  Uso: Iniciar.vbs  (o .\MiniTask.ps1)
#  Atajos por defecto: F9 grabar/parar | F10 reproducir | F11 bucle
#  (configurables en la propia ventana)
# ============================================================

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ---------- Motor de macros (C#) ----------
$macroCode = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

public static class MacroEngine
{
    // ---------- estructuras nativas ----------
    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int X; public int Y; }

    [StructLayout(LayoutKind.Sequential)]
    public struct KBDLLHOOKSTRUCT { public int vkCode; public int scanCode; public int flags; public int time; public IntPtr dwExtraInfo; }

    [StructLayout(LayoutKind.Sequential)]
    public struct MSLLHOOKSTRUCT { public POINT pt; public int mouseData; public int flags; public int time; public IntPtr dwExtraInfo; }

    [StructLayout(LayoutKind.Sequential)]
    public struct MOUSEINPUT { public int dx; public int dy; public int mouseData; public int dwFlags; public int time; public IntPtr dwExtraInfo; }

    [StructLayout(LayoutKind.Sequential)]
    public struct KEYBDINPUT { public short wVk; public short wScan; public int dwFlags; public int time; public IntPtr dwExtraInfo; }

    [StructLayout(LayoutKind.Explicit)]
    public struct INPUTUNION
    {
        [FieldOffset(0)] public MOUSEINPUT mi;
        [FieldOffset(0)] public KEYBDINPUT ki;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct INPUT { public int type; public INPUTUNION u; }

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }

    // ventana propia: los clics reproducidos que caigan aqui se ignoran,
    // para que una macro nunca pueda pulsar los botones de MiniTask
    public static IntPtr SelfWindow = IntPtr.Zero;
    [DllImport("user32.dll")]
    static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);

    static bool IsOnSelf(int x, int y)
    {
        if (SelfWindow == IntPtr.Zero) return false;
        RECT r;
        if (!GetWindowRect(SelfWindow, out r)) return false;
        return x >= r.Left && x <= r.Right && y >= r.Top && y <= r.Bottom;
    }

    public delegate IntPtr HookProc(int nCode, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", SetLastError = true)]
    static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);
    [DllImport("user32.dll")]
    static extern bool SetCursorPos(int X, int Y);
    [DllImport("user32.dll")]
    static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")]
    static extern IntPtr SetWindowsHookEx(int idHook, HookProc lpfn, IntPtr hMod, uint dwThreadId);
    [DllImport("user32.dll")]
    static extern bool UnhookWindowsHookEx(IntPtr hhk);
    [DllImport("user32.dll")]
    static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);
    [DllImport("winmm.dll")]
    static extern uint timeBeginPeriod(uint period);
    [DllImport("winmm.dll")]
    static extern uint timeEndPeriod(uint period);

    const int WH_KEYBOARD_LL = 13;
    const int WH_MOUSE_LL = 14;
    const int INPUT_MOUSE = 0;
    const int INPUT_KEYBOARD = 1;
    const int KEYEVENTF_EXTENDEDKEY = 0x0001;
    const int KEYEVENTF_KEYUP = 0x0002;
    const int MOUSEEVENTF_LEFTDOWN = 0x0002;
    const int MOUSEEVENTF_LEFTUP = 0x0004;
    const int MOUSEEVENTF_RIGHTDOWN = 0x0008;
    const int MOUSEEVENTF_RIGHTUP = 0x0010;
    const int MOUSEEVENTF_MIDDLEDOWN = 0x0020;
    const int MOUSEEVENTF_MIDDLEUP = 0x0040;
    const int MOUSEEVENTF_WHEEL = 0x0800;

    // atajos configurables (codigos de tecla virtuales; por defecto F9, F10, F11, F12)
    public static int RecordKey = 120;
    public static int PlayKey = 121;
    public static int LoopKey = 122;
    public static int StopKey = 123;
    public static double DefaultSpeed = 1;
    public static volatile bool CaptureMode = false; // mientras se asigna una tecla en la UI, el hook no intercepta

    public class RecEvent
    {
        public long Ticks;
        public int Type;   // 0 tecla abajo, 1 tecla arriba, 2 raton abajo, 3 raton arriba, 4 mover, 5 rueda
        public int X;
        public int Y;
        public int Data;   // vk o boton (0 izq, 1 der, 2 medio) o delta de rueda
    }

    static List<RecEvent> events = new List<RecEvent>();
    static Stopwatch watch = new Stopwatch();
    static IntPtr kbHook = IntPtr.Zero;
    static IntPtr msHook = IntPtr.Zero;
    static HookProc kbProc;
    static HookProc msProc;
    public static volatile bool IsRecording = false;
    public static volatile bool IsPlaying = false;
    static volatile bool stopPlay = false;
    static Thread playThread;
    static int lastMoveX = -10000, lastMoveY = -10000, lastMoveTime = -10000;

    // ---------- hooks ----------
    static void InstallKeyboardHook()
    {
        if (kbHook == IntPtr.Zero)
        {
            kbProc = new HookProc(KbCallback);
            kbHook = SetWindowsHookEx(WH_KEYBOARD_LL, kbProc, IntPtr.Zero, 0);
        }
    }

    static void InstallMouseHook()
    {
        if (msHook == IntPtr.Zero)
        {
            msProc = new HookProc(MsCallback);
            msHook = SetWindowsHookEx(WH_MOUSE_LL, msProc, IntPtr.Zero, 0);
        }
    }

    static void UninstallMouseHook()
    {
        if (msHook != IntPtr.Zero) { UnhookWindowsHookEx(msHook); msHook = IntPtr.Zero; }
    }

    public static void InstallHotkeyHook()
    {
        InstallKeyboardHook(); // hook de teclado permanente para los atajos globales
    }

    static IntPtr KbCallback(int nCode, IntPtr wParam, IntPtr lParam)
    {
        if (nCode >= 0)
        {
            int msg = (int)wParam;
            KBDLLHOOKSTRUCT kb = (KBDLLHOOKSTRUCT)Marshal.PtrToStructure(lParam, typeof(KBDLLHOOKSTRUCT));
            bool down = (msg == 0x100 || msg == 0x104);
            bool up = (msg == 0x101 || msg == 0x105);
            bool injected = (kb.flags & 0x10) != 0;

            bool isHotkey = !injected && !CaptureMode && (kb.vkCode == RecordKey || kb.vkCode == PlayKey || kb.vkCode == LoopKey || kb.vkCode == StopKey);
            if (isHotkey)
            {
                if (down) HandleHotkey(kb.vkCode);
                return (IntPtr)1; // los atajos propios no se graban ni se dejan pasar
            }
            if (IsRecording)
            {
                if (down) AddEvent(0, 0, 0, kb.vkCode);
                else if (up) AddEvent(1, 0, 0, kb.vkCode);
            }
        }
        return CallNextHookEx(IntPtr.Zero, nCode, wParam, lParam);
    }

    static void HandleHotkey(int vk)
    {
        if (vk == StopKey)
        {
            if (IsRecording) StopRecording();
            if (IsPlaying) StopPlayback();
            return;
        }
        if (vk == RecordKey)
        {
            if (IsRecording) StopRecording();
            else if (!IsPlaying) StartRecording();
            return;
        }
        if (vk == PlayKey)
        {
            if (IsPlaying) StopPlayback();
            else if (!IsRecording) Play(1, DefaultSpeed);
            return;
        }
        if (vk == LoopKey)
        {
            if (IsPlaying) StopPlayback();
            else if (!IsRecording) Play(0, DefaultSpeed);
        }
    }

    static IntPtr MsCallback(int nCode, IntPtr wParam, IntPtr lParam)
    {
        if (nCode >= 0 && IsRecording)
        {
            int msg = (int)wParam;
            MSLLHOOKSTRUCT ms = (MSLLHOOKSTRUCT)Marshal.PtrToStructure(lParam, typeof(MSLLHOOKSTRUCT));
            long now = watch.ElapsedMilliseconds;
            switch (msg)
            {
                case 0x200: // mover
                    if (Math.Abs(ms.pt.X - lastMoveX) > 4 || Math.Abs(ms.pt.Y - lastMoveY) > 4 || now - lastMoveTime > 30)
                    {
                        lastMoveX = ms.pt.X; lastMoveY = ms.pt.Y; lastMoveTime = (int)now;
                        AddEvent(4, ms.pt.X, ms.pt.Y, 0);
                    }
                    break;
                case 0x201: AddEvent(2, ms.pt.X, ms.pt.Y, 0); break;
                case 0x202: AddEvent(3, ms.pt.X, ms.pt.Y, 0); break;
                case 0x204: AddEvent(2, ms.pt.X, ms.pt.Y, 1); break;
                case 0x205: AddEvent(3, ms.pt.X, ms.pt.Y, 1); break;
                case 0x207: AddEvent(2, ms.pt.X, ms.pt.Y, 2); break;
                case 0x208: AddEvent(3, ms.pt.X, ms.pt.Y, 2); break;
                case 0x20A: AddEvent(5, ms.pt.X, ms.pt.Y, (int)(short)(ms.mouseData >> 16)); break;
            }
        }
        return CallNextHookEx(IntPtr.Zero, nCode, wParam, lParam);
    }

    static void AddEvent(int type, int x, int y, int data)
    {
        RecEvent ev = new RecEvent();
        ev.Ticks = watch.ElapsedMilliseconds;
        ev.Type = type;
        ev.X = x;
        ev.Y = y;
        ev.Data = data;
        lock (events) { events.Add(ev); }
    }

    // ---------- API ----------
    // Debe llamarse una sola vez al inicio: sin esto, en pantallas con escalado
    // (125 %, 150 %...) SetCursorPos usa coordenadas virtuales y los clics caen
    // desplazados respecto a lo grabado por el hook.
    public static void MakeDpiAware()
    {
        try { SetProcessDPIAware(); } catch (Exception) { }
    }

    public static bool StartRecording()
    {
        if (IsPlaying) StopPlayback();
        lock (events) { events.Clear(); }
        watch.Reset();
        watch.Start();
        lastMoveX = -10000; lastMoveY = -10000; lastMoveTime = -10000;
        InstallKeyboardHook();
        InstallMouseHook();
        if (kbHook == IntPtr.Zero || msHook == IntPtr.Zero) { UninstallMouseHook(); return false; }
        IsRecording = true;
        return true;
    }

    public static void StopRecording()
    {
        IsRecording = false;
        UninstallMouseHook();
        watch.Stop();
    }

    public static int GetEventCount()
    {
        lock (events) { return events.Count; }
    }

    public static long GetDurationMs()
    {
        lock (events) { return events.Count == 0 ? 0 : events[events.Count - 1].Ticks; }
    }

    public static void ClearEvents()
    {
        lock (events) { events.Clear(); }
    }

    public static void Play(int times, double speed)
    {
        if (IsRecording) StopRecording();
        if (IsPlaying) return;
        lock (events) { if (events.Count == 0) return; }
        if (speed <= 0) speed = 1;
        stopPlay = false;
        InstallKeyboardHook(); // para poder detener con los atajos
        IsPlaying = true;
        double sp = speed;
        playThread = new Thread(delegate() { PlayLoop(times, sp); });
        playThread.IsBackground = true;
        playThread.Start();
    }

    // Temporizacion absoluta: cada evento se programa respecto al inicio de la
    // reproduccion (no acumula retraso) y con resolucion de 1 ms (timeBeginPeriod).
    static void PlayLoop(int times, double speed)
    {
        List<RecEvent> snapshot;
        lock (events) { snapshot = new List<RecEvent>(events); }
        int loops = 0;
        timeBeginPeriod(1);
        try
        {
            while (!stopPlay && (times <= 0 || loops < times))
            {
                Stopwatch pbWatch = Stopwatch.StartNew();
                foreach (RecEvent ev in snapshot)
                {
                    long target = (long)(ev.Ticks / speed);
                    while (!stopPlay)
                    {
                        long remaining = target - pbWatch.ElapsedMilliseconds;
                        if (remaining <= 0) break;
                        if (remaining > 2) Thread.Sleep((int)Math.Min(remaining - 1, 10));
                        else Thread.SpinWait(150);
                    }
                    if (stopPlay) return;
                    Dispatch(ev);
                }
                loops++;
                if (times <= 0) Thread.Sleep(150);
            }
        }
        finally
        {
            timeEndPeriod(1);
            IsPlaying = false;
        }
    }

    static bool IsExtendedKey(int vk)
    {
        // flechas, inicio/fin, insert/supr, page up/down, teclas win, numpad divide, ctrl/alt derechos
        return (vk >= 0x21 && vk <= 0x28) || vk == 0x2D || vk == 0x2E || (vk >= 0x5B && vk <= 0x5D)
            || vk == 0x6F || vk == 0x90 || vk == 0xA3 || vk == 0xA5;
    }

    static void Dispatch(RecEvent ev)
    {
        INPUT[] arr = new INPUT[1];
        switch (ev.Type)
        {
            case 0:
                arr[0].type = INPUT_KEYBOARD;
                arr[0].u.ki.wVk = (short)ev.Data;
                arr[0].u.ki.dwFlags = IsExtendedKey(ev.Data) ? KEYEVENTF_EXTENDEDKEY : 0;
                break;
            case 1:
                arr[0].type = INPUT_KEYBOARD;
                arr[0].u.ki.wVk = (short)ev.Data;
                arr[0].u.ki.dwFlags = KEYEVENTF_KEYUP | (IsExtendedKey(ev.Data) ? KEYEVENTF_EXTENDEDKEY : 0);
                break;
            case 4:
                SetCursorPos(ev.X, ev.Y);
                return;
            case 2:
                if (IsOnSelf(ev.X, ev.Y)) return;
                SetCursorPos(ev.X, ev.Y);
                arr[0].type = INPUT_MOUSE;
                arr[0].u.mi.dwFlags = ev.Data == 0 ? MOUSEEVENTF_LEFTDOWN : (ev.Data == 1 ? MOUSEEVENTF_RIGHTDOWN : MOUSEEVENTF_MIDDLEDOWN);
                break;
            case 3:
                if (IsOnSelf(ev.X, ev.Y)) return;
                arr[0].type = INPUT_MOUSE;
                arr[0].u.mi.dwFlags = ev.Data == 0 ? MOUSEEVENTF_LEFTUP : (ev.Data == 1 ? MOUSEEVENTF_RIGHTUP : MOUSEEVENTF_MIDDLEUP);
                break;
            case 5:
                if (IsOnSelf(ev.X, ev.Y)) return;
                arr[0].type = INPUT_MOUSE;
                arr[0].u.mi.dwFlags = MOUSEEVENTF_WHEEL;
                arr[0].u.mi.mouseData = ev.Data;
                break;
            default:
                return;
        }
        SendInput(1, arr, Marshal.SizeOf(typeof(INPUT)));
    }

    public static void StopPlayback()
    {
        stopPlay = true;
    }

    // ---------- guardar / cargar ----------
    public static void SaveMacro(string path)
    {
        List<RecEvent> snapshot;
        lock (events) { snapshot = new List<RecEvent>(events); }
        using (StreamWriter sw = new StreamWriter(path))
        {
            sw.WriteLine("# MiniTask macro v1");
            foreach (RecEvent ev in snapshot)
                sw.WriteLine(ev.Ticks + "|" + ev.Type + "|" + ev.X + "|" + ev.Y + "|" + ev.Data);
        }
    }

    public static int LoadMacro(string path)
    {
        if (IsRecording) StopRecording();
        if (IsPlaying) StopPlayback();
        List<RecEvent> loaded = new List<RecEvent>();
        foreach (string line in File.ReadAllLines(path))
        {
            if (line.Length == 0 || line[0] == '#') continue;
            string[] parts = line.Split('|');
            if (parts.Length != 5) continue;
            RecEvent ev = new RecEvent();
            ev.Ticks = long.Parse(parts[0]);
            ev.Type = int.Parse(parts[1]);
            ev.X = int.Parse(parts[2]);
            ev.Y = int.Parse(parts[3]);
            ev.Data = int.Parse(parts[4]);
            loaded.Add(ev);
        }
        lock (events) { events.Clear(); events.AddRange(loaded); }
        return loaded.Count;
    }
}
'@
if (-not ('MacroEngine' -as [type])) { Add-Type -TypeDefinition $macroCode }
[MacroEngine]::MakeDpiAware()

# ---------- Interfaz ----------
[System.Windows.Forms.Application]::EnableVisualStyles()

# Icono de la app (ICO en base64 para que todo siga siendo un unico archivo)
$iconB64 = 'AAABAAEAICAQAAAAAADoAgAAFgAAACgAAAAgAAAAQAAAAAEABAAAAAAAgAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAACAAAAAgIAAgAAAAIAAgACAgAAAgICAAMDAwAAAAP8AAP8AAAD//wD/AAAA/wD/AP//AAD///8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABHdAADMAATMQAAAAAAAAAAeIcAN3MAN3MAAAAAAAAAAHiHADdzADdzAAAAAAAAAAB4hwA3cwA3cwAAAAAAAAAAeIcAN3MAN3MAAAAAAAAAAHiHADdzADdzAAAAAAAAAAB4hwA3cwA3cwAAAAAAAAAAeIcAN3MAN3MAAAAAAAAAAHiHADdzABMxAAAAAAAAAAB4hwA3cwAAAAAAAAAAAAAAeIcAN3MAAAAAAAAAAAAAAHiHADdzAAAAAAAAAAAAAAB4hwADMAAAAAAAAAAAAAAAeIcAAAAAAAAAAAAAAAAAAHiHAAAAAAAAAAAAAAAAAAB4hwAAAAAAAAAAAAAAAAAAR3QAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAAAABwAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAMAAAAHgAAAD/////w=='

$colBg      = [System.Drawing.Color]::FromArgb(24, 24, 24)
$colSurface = [System.Drawing.Color]::FromArgb(31, 31, 31)
$colHover   = [System.Drawing.Color]::FromArgb(38, 38, 38)
$colText    = [System.Drawing.Color]::FromArgb(224, 224, 224)
$colMuted   = [System.Drawing.Color]::FromArgb(130, 130, 130)
$colRed     = [System.Drawing.Color]::FromArgb(220, 120, 120)
$colGreen   = [System.Drawing.Color]::FromArgb(140, 200, 140)

$form = New-Object System.Windows.Forms.Form
$form.Text = 'MiniTask'
$form.Size = New-Object System.Drawing.Size(580, 340)
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)
$form.BackColor = $colBg
$form.ForeColor = $colText
try {
    $script:iconStream = New-Object IO.MemoryStream (, [Convert]::FromBase64String($iconB64))
    $form.Icon = New-Object System.Drawing.Icon($script:iconStream)
} catch { }

$layout = New-Object System.Windows.Forms.TableLayoutPanel
$layout.Dock = 'Fill'
$layout.ColumnCount = 1
$layout.Padding = New-Object System.Windows.Forms.Padding(24, 16, 24, 12)
$layout.RowCount = 6
$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Absolute, 38))) | Out-Null
$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Absolute, 44))) | Out-Null
$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Absolute, 38))) | Out-Null
$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Absolute, 38))) | Out-Null
$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Absolute, 38))) | Out-Null
$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
$form.Controls.Add($layout)

# ----- Estado -----
$statusRow = New-Object System.Windows.Forms.TableLayoutPanel
$statusRow.Dock = 'Fill'
$statusRow.ColumnCount = 2
$statusRow.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle ([System.Windows.Forms.SizeType]::Percent, 60))) | Out-Null
$statusRow.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle ([System.Windows.Forms.SizeType]::Percent, 40))) | Out-Null
$layout.Controls.Add($statusRow, 0, 0)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = 'Listo'
$lblStatus.AutoSize = $true
$lblStatus.Font = New-Object System.Drawing.Font('Segoe UI', 12)
$lblStatus.ForeColor = $colMuted
$statusRow.Controls.Add($lblStatus, 0, 0)

# ----- Botones -----
$btnRow = New-Object System.Windows.Forms.FlowLayoutPanel
$btnRow.Dock = 'Fill'
$btnRow.WrapContents = $false
$layout.Controls.Add($btnRow, 0, 1)

function New-FlatButton {
    param([string]$Text, [int]$Width = 128)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.Size = New-Object System.Drawing.Size($Width, 32)
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.FlatAppearance.MouseOverBackColor = $colHover
    $b.FlatAppearance.MouseDownBackColor = $colHover
    $b.BackColor = $colSurface
    $b.ForeColor = $colText
    $b.Margin = New-Object System.Windows.Forms.Padding(0, 2, 8, 0)
    $b.Cursor = 'Hand'
    return $b
}

$btnRec  = New-FlatButton 'Grabar'
$btnPlay = New-FlatButton 'Reproducir'
$btnStop = New-FlatButton 'Detener'
$btnRow.Controls.Add($btnRec)
$btnRow.Controls.Add($btnPlay)
$btnRow.Controls.Add($btnStop)

# ----- Opciones -----
$optRow = New-Object System.Windows.Forms.FlowLayoutPanel
$optRow.Dock = 'Fill'
$optRow.WrapContents = $false
$layout.Controls.Add($optRow, 0, 2)

$chkLoop = New-Object System.Windows.Forms.CheckBox
$chkLoop.Text = 'Bucle'
$chkLoop.AutoSize = $true
$chkLoop.ForeColor = $colText
$chkLoop.Margin = New-Object System.Windows.Forms.Padding(2, 8, 12, 0)
$optRow.Controls.Add($chkLoop)

$lblTimes = New-Object System.Windows.Forms.Label
$lblTimes.Text = 'repeticiones:'
$lblTimes.AutoSize = $true
$lblTimes.ForeColor = $colMuted
$lblTimes.Margin = New-Object System.Windows.Forms.Padding(0, 9, 6, 0)
$optRow.Controls.Add($lblTimes)

$numTimes = New-Object System.Windows.Forms.NumericUpDown
$numTimes.Minimum = 1
$numTimes.Maximum = 100000
$numTimes.Value = 1
$numTimes.Width = 64
$numTimes.BackColor = $colSurface
$numTimes.ForeColor = $colText
$numTimes.BorderStyle = 'None'
$numTimes.Margin = New-Object System.Windows.Forms.Padding(0, 6, 16, 0)
$optRow.Controls.Add($numTimes)

$lblSpeed = New-Object System.Windows.Forms.Label
$lblSpeed.Text = 'velocidad:'
$lblSpeed.AutoSize = $true
$lblSpeed.ForeColor = $colMuted
$lblSpeed.Margin = New-Object System.Windows.Forms.Padding(0, 9, 6, 0)
$optRow.Controls.Add($lblSpeed)

$numSpeed = New-Object System.Windows.Forms.NumericUpDown
$numSpeed.DecimalPlaces = 2
$numSpeed.Increment = 0.25
$numSpeed.Minimum = 0.25
$numSpeed.Maximum = 4
$numSpeed.Value = 1
$numSpeed.Width = 64
$numSpeed.BackColor = $colSurface
$numSpeed.ForeColor = $colText
$numSpeed.BorderStyle = 'None'
$numSpeed.Margin = New-Object System.Windows.Forms.Padding(0, 6, 6, 0)
$optRow.Controls.Add($numSpeed)

$lblSpeedX = New-Object System.Windows.Forms.Label
$lblSpeedX.Text = 'x'
$lblSpeedX.AutoSize = $true
$lblSpeedX.ForeColor = $colMuted
$lblSpeedX.Margin = New-Object System.Windows.Forms.Padding(0, 9, 0, 0)
$optRow.Controls.Add($lblSpeedX)

# ----- Atajos -----
$keyRow = New-Object System.Windows.Forms.FlowLayoutPanel
$keyRow.Dock = 'Fill'
$keyRow.WrapContents = $false
$layout.Controls.Add($keyRow, 0, 3)

function New-KeyLabel {
    param([string]$Text)
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text
    $l.AutoSize = $true
    $l.ForeColor = $colMuted
    $l.Margin = New-Object System.Windows.Forms.Padding(0, 9, 6, 0)
    return $l
}

function New-KeyCapture {
    param([int]$Vk)
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.ReadOnly = $true
    $tb.Width = 54
    $tb.TextAlign = 'Center'
    $tb.ShortcutsEnabled = $false
    $tb.BackColor = $colSurface
    $tb.ForeColor = $colText
    $tb.BorderStyle = 'None'
    $tb.Margin = New-Object System.Windows.Forms.Padding(0, 5, 8, 0)
    $tb.Tag = $Vk
    $tb.Text = ([System.Windows.Forms.Keys]$Vk).ToString()
    return $tb
}

$lblKeys = New-KeyLabel 'atajos:'
$keyRow.Controls.Add($lblKeys)
$keyRow.Controls.Add((New-KeyLabel 'grabar'))
$keyRec = New-KeyCapture 120   # F9
$keyRow.Controls.Add($keyRec)
$keyRow.Controls.Add((New-KeyLabel 'reproducir'))
$keyPlay = New-KeyCapture 121  # F10
$keyRow.Controls.Add($keyPlay)
$keyRow.Controls.Add((New-KeyLabel 'bucle'))
$keyLoop = New-KeyCapture 122  # F11
$keyRow.Controls.Add($keyLoop)
$keyRow.Controls.Add((New-KeyLabel 'detener'))
$keyStop = New-KeyCapture 123  # F12
$keyRow.Controls.Add($keyStop)

# ----- Archivos -----
$fileRow = New-Object System.Windows.Forms.FlowLayoutPanel
$fileRow.Dock = 'Fill'
$fileRow.WrapContents = $false
$layout.Controls.Add($fileRow, 0, 4)

$btnSave = New-FlatButton 'Guardar macro'
$btnLoad = New-FlatButton 'Cargar macro'
$fileRow.Controls.Add($btnSave)
$fileRow.Controls.Add($btnLoad)

# ----- Pista inferior -----
$lblHint = New-Object System.Windows.Forms.Label
$lblHint.Text = ''
$lblHint.AutoSize = $true
$lblHint.ForeColor = $colMuted
$lblHint.Font = New-Object System.Drawing.Font('Segoe UI', 8)
$lblHint.Margin = New-Object System.Windows.Forms.Padding(2, 6, 0, 0)
$layout.Controls.Add($lblHint, 0, 5)

# ---------- Logica ----------
$script:keyBoxes = @($keyRec, $keyPlay, $keyLoop, $keyStop)
$script:keyMap = @{
    $keyRec  = 'RecordKey'
    $keyPlay = 'PlayKey'
    $keyLoop = 'LoopKey'
    $keyStop = 'StopKey'
}

function Update-Hint {
    $lblHint.Text = ('{0} grabar / parar  -  {1} reproducir / parar  -  {2} bucle / parar  -  {3} detener' -f $keyRec.Text, $keyPlay.Text, $keyLoop.Text, $keyStop.Text)
}

$captureHandler = {
    param($sender, $e)
    $e.SuppressKeyPress = $true
    if (-not [MacroEngine]::CaptureMode) { return }
    $vk = $e.KeyValue
    # modificadores solos no valen como atajo
    if ($vk -eq 16 -or $vk -eq 17 -or $vk -eq 18 -or ($vk -ge 160 -and $vk -le 165) -or $vk -eq 91 -or $vk -eq 92) {
        $lblHint.Text = 'Esa tecla es solo un modificador; elige otra.'
        return
    }
    foreach ($other in $script:keyBoxes) {
        if ($other -ne $sender -and [int]$other.Tag -eq $vk) {
            $lblHint.Text = 'Esa tecla ya esta en uso por otro atajo.'
            return
        }
    }
    $sender.Tag = $vk
    $sender.Text = ([System.Windows.Forms.Keys]$vk).ToString()
    switch ($script:keyMap[$sender]) {
        'RecordKey' { [MacroEngine]::RecordKey = $vk }
        'PlayKey'   { [MacroEngine]::PlayKey = $vk }
        'LoopKey'   { [MacroEngine]::LoopKey = $vk }
        'StopKey'   { [MacroEngine]::StopKey = $vk }
    }
    Update-Hint
    # captura terminada: desarmar y soltar el foco para que no siga "esperando escritura"
    [MacroEngine]::CaptureMode = $false
    try { $form.ActiveControl = $null } catch { }
}
foreach ($box in $script:keyBoxes) {
    $box.add_KeyDown($captureHandler)
    $box.add_Enter({ [MacroEngine]::CaptureMode = $true })
    $box.add_Leave({
        [MacroEngine]::CaptureMode = $false
        Update-Hint
    })
}

$btnRec.add_Click({
    if ([MacroEngine]::IsRecording) {
        [MacroEngine]::StopRecording()
    } else {
        if (-not [MacroEngine]::StartRecording()) {
            [System.Windows.Forms.MessageBox]::Show('No se pudo instalar el hook de entrada.', 'MiniTask', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
        }
    }
})

$btnPlay.add_Click({
    if ([MacroEngine]::IsPlaying) { [MacroEngine]::StopPlayback(); return }
    $times = 1
    if ($chkLoop.Checked) { $times = 0 } else { $times = [int]$numTimes.Value }
    [MacroEngine]::Play($times, [double]$numSpeed.Value)
})

$btnStop.add_Click({
    [MacroEngine]::StopRecording()
    [MacroEngine]::StopPlayback()
})

$btnSave.add_Click({
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = 'Macro MiniTask (*.mrec)|*.mrec|Todos los archivos (*.*)|*.*'
    $dlg.FileName = 'macro.mrec'
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        [MacroEngine]::SaveMacro($dlg.FileName)
    }
})

$btnLoad.add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Filter = 'Macro MiniTask (*.mrec)|*.mrec|Todos los archivos (*.*)|*.*'
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        [MacroEngine]::LoadMacro($dlg.FileName) | Out-Null
    }
})

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 250
$timer.add_Tick({
    if ([MacroEngine]::IsRecording) {
        $lblStatus.Text = 'Grabando...'
        $lblStatus.ForeColor = $colRed
    } elseif ([MacroEngine]::IsPlaying) {
        $lblStatus.Text = 'Reproduciendo...'
        $lblStatus.ForeColor = $colGreen
    } else {
        $lblStatus.Text = 'Listo'
        $lblStatus.ForeColor = $colMuted
    }
})
$timer.Start()

$form.add_Load({
    [MacroEngine]::SelfWindow = $form.Handle
    [MacroEngine]::InstallHotkeyHook()
    [MacroEngine]::DefaultSpeed = [double]$numSpeed.Value
    Update-Hint
})

$numSpeed.add_ValueChanged({ [MacroEngine]::DefaultSpeed = [double]$numSpeed.Value })

$form.add_FormClosed({
    $timer.Stop()
    [MacroEngine]::StopRecording()
    [MacroEngine]::StopPlayback()
})

$form.ShowDialog() | Out-Null
