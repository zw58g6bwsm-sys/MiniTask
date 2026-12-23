Option Explicit
Dim fso, sh, tmp, f, data, exe
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
data = ""
data = data & Join(Array( _
  "# ============================================================", _
  "#  MiniTask - grabador y reproductor de macros (estilo TinyTask)", _
  "#  Uso: Iniciar.vbs  (o .\MiniTask.ps1)", _
  "#  Atajos por defecto: F9 grabar/parar | F10 reproducir | F11 bucle", _
  "#  (configurables en la propia ventana)", _
  "# ============================================================", _
  "", _
  "Add-Type -AssemblyName System.Windows.Forms", _
  "Add-Type -AssemblyName System.Drawing", _
  "", _
  "# ---------- Motor de macros (C#) ----------", _
  "$macroCode = @'", _
  "using System;", _
  "using System.Collections.Generic;", _
  "using System.Diagnostics;", _
  "using System.IO;", _
  "using System.Runtime.InteropServices;", _
  "using System.Threading;", _
  "", _
  "public static class MacroEngine", _
  "{", _
  "    // ---------- estructuras nativas ----------", _
  "    [StructLayout(LayoutKind.Sequential)]", _
  "    public struct POINT { public int X; public int Y; }", _
  "", _
  "    [StructLayout(LayoutKind.Sequential)]", _
  "    public struct KBDLLHOOKSTRUCT { public int vkCode; public int scanCode; public int flags; public int time; public IntPtr dwExtraInfo; }", _
  "", _
  "    [StructLayout(LayoutKind.Sequential)]", _
  "    public struct MSLLHOOKSTRUCT { public POINT pt; public int mouseData; public int flags; public int time; public IntPtr dwExtraInfo; }", _
  "", _
  "    [StructLayout(LayoutKind.Sequential)]", _
  "    public struct MOUSEINPUT { public int dx; public int dy; public int mouseData; public int dwFlags; public int time; public IntPtr dwExtraInfo; }", _
  "", _
  "    [StructLayout(LayoutKind.Sequential)]", _
  "    public struct KEYBDINPUT { public short wVk; public short wScan; public int dwFlags; public int time; public IntPtr dwExtraInfo; }", _
  "", _
  "    [StructLayout(LayoutKind.Explicit)]", _
  "    public struct INPUTUNION", _
  "    {", _
  "        [FieldOffset(0)] public MOUSEINPUT mi;", _
  "        [FieldOffset(0)] public KEYBDINPUT ki;", _
  "    }", _
  "", _
  "    [StructLayout(LayoutKind.Sequential)]", _
  "    public struct INPUT { public int type; public INPUTUNION u; }", _
  "", _
  "    [StructLayout(LayoutKind.Sequential)]", _
  "    public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }", _
  "" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "    // ventana propia: los clics reproducidos que caigan aqui se ignoran,", _
  "    // para que una macro nunca pueda pulsar los botones de MiniTask", _
  "    public static IntPtr SelfWindow = IntPtr.Zero;", _
  "    [DllImport(""user32.dll"")]", _
  "    static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);", _
  "", _
  "    static bool IsOnSelf(int x, int y)", _
  "    {", _
  "        if (SelfWindow == IntPtr.Zero) return false;", _
  "        RECT r;", _
  "        if (!GetWindowRect(SelfWindow, out r)) return false;", _
  "        return x >= r.Left && x <= r.Right && y >= r.Top && y <= r.Bottom;", _
  "    }", _
  "", _
  "    public delegate IntPtr HookProc(int nCode, IntPtr wParam, IntPtr lParam);", _
  "", _
  "    [DllImport(""user32.dll"", SetLastError = true)]", _
  "    static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);", _
  "    [DllImport(""user32.dll"")]", _
  "    static extern bool SetCursorPos(int X, int Y);", _
  "    [DllImport(""user32.dll"")]", _
  "    static extern bool SetProcessDPIAware();", _
  "    [DllImport(""user32.dll"")]", _
  "    static extern IntPtr SetWindowsHookEx(int idHook, HookProc lpfn, IntPtr hMod, uint dwThreadId);", _
  "    [DllImport(""user32.dll"")]", _
  "    static extern bool UnhookWindowsHookEx(IntPtr hhk);", _
  "    [DllImport(""user32.dll"")]", _
  "    static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);", _
  "    [DllImport(""winmm.dll"")]", _
  "    static extern uint timeBeginPeriod(uint period);", _
  "    [DllImport(""winmm.dll"")]", _
  "    static extern uint timeEndPeriod(uint period);", _
  "", _
  "    const int WH_KEYBOARD_LL = 13;", _
  "    const int WH_MOUSE_LL = 14;", _
  "    const int INPUT_MOUSE = 0;", _
  "    const int INPUT_KEYBOARD = 1;", _
  "    const int KEYEVENTF_EXTENDEDKEY = 0x0001;", _
  "    const int KEYEVENTF_KEYUP = 0x0002;", _
  "    const int MOUSEEVENTF_LEFTDOWN = 0x0002;", _
  "    const int MOUSEEVENTF_LEFTUP = 0x0004;", _
  "    const int MOUSEEVENTF_RIGHTDOWN = 0x0008;", _
  "    const int MOUSEEVENTF_RIGHTUP = 0x0010;", _
  "    const int MOUSEEVENTF_MIDDLEDOWN = 0x0020;", _
  "    const int MOUSEEVENTF_MIDDLEUP = 0x0040;", _
  "    const int MOUSEEVENTF_WHEEL = 0x0800;", _
  "", _
  "    // atajos configurables (codigos de tecla virtuales; por defecto F9, F10, F11, F12)", _
  "    public static int RecordKey = 120;", _
  "    public static int PlayKey = 121;" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "    public static int LoopKey = 122;", _
  "    public static int StopKey = 123;", _
  "    public static double DefaultSpeed = 1;", _
  "    public static volatile bool CaptureMode = false; // mientras se asigna una tecla en la UI, el hook no intercepta", _
  "", _
  "    public class RecEvent", _
  "    {", _
  "        public long Ticks;", _
  "        public int Type;   // 0 tecla abajo, 1 tecla arriba, 2 raton abajo, 3 raton arriba, 4 mover, 5 rueda", _
  "        public int X;", _
  "        public int Y;", _
  "        public int Data;   // vk o boton (0 izq, 1 der, 2 medio) o delta de rueda", _
  "    }", _
  "", _
  "    static List<RecEvent> events = new List<RecEvent>();", _
  "    static Stopwatch watch = new Stopwatch();", _
  "    static IntPtr kbHook = IntPtr.Zero;", _
  "    static IntPtr msHook = IntPtr.Zero;", _
  "    static HookProc kbProc;", _
  "    static HookProc msProc;", _
  "    public static volatile bool IsRecording = false;", _
  "    public static volatile bool IsPlaying = false;", _
  "    static volatile bool stopPlay = false;", _
  "    static Thread playThread;", _
  "    static int lastMoveX = -10000, lastMoveY = -10000, lastMoveTime = -10000;", _
  "", _
  "    // ---------- hooks ----------", _
  "    static void InstallKeyboardHook()", _
  "    {", _
  "        if (kbHook == IntPtr.Zero)", _
  "        {", _
  "            kbProc = new HookProc(KbCallback);", _
  "            kbHook = SetWindowsHookEx(WH_KEYBOARD_LL, kbProc, IntPtr.Zero, 0);", _
  "        }", _
  "    }", _
  "", _
  "    static void InstallMouseHook()", _
  "    {", _
  "        if (msHook == IntPtr.Zero)", _
  "        {", _
  "            msProc = new HookProc(MsCallback);", _
  "            msHook = SetWindowsHookEx(WH_MOUSE_LL, msProc, IntPtr.Zero, 0);", _
  "        }", _
  "    }", _
  "", _
  "    static void UninstallMouseHook()", _
  "    {", _
  "        if (msHook != IntPtr.Zero) { UnhookWindowsHookEx(msHook); msHook = IntPtr.Zero; }", _
  "    }", _
  "" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "    public static void InstallHotkeyHook()", _
  "    {", _
  "        InstallKeyboardHook(); // hook de teclado permanente para los atajos globales", _
  "    }", _
  "", _
  "    static IntPtr KbCallback(int nCode, IntPtr wParam, IntPtr lParam)", _
  "    {", _
  "        if (nCode >= 0)", _
  "        {", _
  "            int msg = (int)wParam;", _
  "            KBDLLHOOKSTRUCT kb = (KBDLLHOOKSTRUCT)Marshal.PtrToStructure(lParam, typeof(KBDLLHOOKSTRUCT));", _
  "            bool down = (msg == 0x100 || msg == 0x104);", _
  "            bool up = (msg == 0x101 || msg == 0x105);", _
  "            bool injected = (kb.flags & 0x10) != 0;", _
  "", _
  "            bool isHotkey = !injected && !CaptureMode && (kb.vkCode == RecordKey || kb.vkCode == PlayKey || kb.vkCode == LoopKey || kb.vkCode == StopKey);", _
  "            if (isHotkey)", _
  "            {", _
  "                if (down) HandleHotkey(kb.vkCode);", _
  "                return (IntPtr)1; // los atajos propios no se graban ni se dejan pasar", _
  "            }", _
  "            if (IsRecording)", _
  "            {", _
  "                if (down) AddEvent(0, 0, 0, kb.vkCode);", _
  "                else if (up) AddEvent(1, 0, 0, kb.vkCode);", _
  "            }", _
  "        }", _
  "        return CallNextHookEx(IntPtr.Zero, nCode, wParam, lParam);", _
  "    }", _
  "", _
  "    static void HandleHotkey(int vk)", _
  "    {", _
  "        if (vk == StopKey)", _
  "        {", _
  "            if (IsRecording) StopRecording();", _
  "            if (IsPlaying) StopPlayback();", _
  "            return;", _
  "        }", _
  "        if (vk == RecordKey)", _
  "        {", _
  "            if (IsRecording) StopRecording();", _
  "            else if (!IsPlaying) StartRecording();", _
  "            return;", _
  "        }", _
  "        if (vk == PlayKey)", _
  "        {", _
  "            if (IsPlaying) StopPlayback();", _
  "            else if (!IsRecording) Play(1, DefaultSpeed);", _
  "            return;", _
  "        }" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "        if (vk == LoopKey)", _
  "        {", _
  "            if (IsPlaying) StopPlayback();", _
  "            else if (!IsRecording) Play(0, DefaultSpeed);", _
  "        }", _
  "    }", _
  "", _
  "    static IntPtr MsCallback(int nCode, IntPtr wParam, IntPtr lParam)", _
  "    {", _
  "        if (nCode >= 0 && IsRecording)", _
  "        {", _
  "            int msg = (int)wParam;", _
  "            MSLLHOOKSTRUCT ms = (MSLLHOOKSTRUCT)Marshal.PtrToStructure(lParam, typeof(MSLLHOOKSTRUCT));", _
  "            long now = watch.ElapsedMilliseconds;", _
  "            switch (msg)", _
  "            {", _
  "                case 0x200: // mover", _
  "                    if (Math.Abs(ms.pt.X - lastMoveX) > 4 || Math.Abs(ms.pt.Y - lastMoveY) > 4 || now - lastMoveTime > 30)", _
  "                    {", _
  "                        lastMoveX = ms.pt.X; lastMoveY = ms.pt.Y; lastMoveTime = (int)now;", _
  "                        AddEvent(4, ms.pt.X, ms.pt.Y, 0);", _
  "                    }", _
  "                    break;", _
  "                case 0x201: AddEvent(2, ms.pt.X, ms.pt.Y, 0); break;", _
  "                case 0x202: AddEvent(3, ms.pt.X, ms.pt.Y, 0); break;", _
  "                case 0x204: AddEvent(2, ms.pt.X, ms.pt.Y, 1); break;", _
  "                case 0x205: AddEvent(3, ms.pt.X, ms.pt.Y, 1); break;", _
  "                case 0x207: AddEvent(2, ms.pt.X, ms.pt.Y, 2); break;", _
  "                case 0x208: AddEvent(3, ms.pt.X, ms.pt.Y, 2); break;", _
  "                case 0x20A: AddEvent(5, ms.pt.X, ms.pt.Y, (int)(short)(ms.mouseData >> 16)); break;", _
  "            }", _
  "        }", _
  "        return CallNextHookEx(IntPtr.Zero, nCode, wParam, lParam);", _
  "    }", _
  "", _
  "    static void AddEvent(int type, int x, int y, int data)", _
  "    {", _
  "        RecEvent ev = new RecEvent();", _
  "        ev.Ticks = watch.ElapsedMilliseconds;", _
  "        ev.Type = type;", _
  "        ev.X = x;", _
  "        ev.Y = y;", _
  "        ev.Data = data;", _
  "        lock (events) { events.Add(ev); }", _
  "    }", _
  "", _
  "    // ---------- API ----------", _
  "    // Debe llamarse una sola vez al inicio: sin esto, en pantallas con escalado", _
  "    // (125 %, 150 %...) SetCursorPos usa coordenadas virtuales y los clics caen", _
  "    // desplazados respecto a lo grabado por el hook." _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "    public static void MakeDpiAware()", _
  "    {", _
  "        try { SetProcessDPIAware(); } catch (Exception) { }", _
  "    }", _
  "", _
  "    public static bool StartRecording()", _
  "    {", _
  "        if (IsPlaying) StopPlayback();", _
  "        lock (events) { events.Clear(); }", _
  "        watch.Reset();", _
  "        watch.Start();", _
  "        lastMoveX = -10000; lastMoveY = -10000; lastMoveTime = -10000;", _
  "        InstallKeyboardHook();", _
  "        InstallMouseHook();", _
  "        if (kbHook == IntPtr.Zero || msHook == IntPtr.Zero) { UninstallMouseHook(); return false; }", _
  "        IsRecording = true;", _
  "        return true;", _
  "    }", _
  "", _
  "    public static void StopRecording()", _
  "    {", _
  "        IsRecording = false;", _
  "        UninstallMouseHook();", _
  "        watch.Stop();", _
  "    }", _
  "", _
  "    public static int GetEventCount()", _
  "    {", _
  "        lock (events) { return events.Count; }", _
  "    }", _
  "", _
  "    public static long GetDurationMs()", _
  "    {", _
  "        lock (events) { return events.Count == 0 ? 0 : events[events.Count - 1].Ticks; }", _
  "    }", _
  "", _
  "    public static void ClearEvents()", _
  "    {", _
  "        lock (events) { events.Clear(); }", _
  "    }", _
  "", _
  "    public static void Play(int times, double speed)", _
  "    {", _
  "        if (IsRecording) StopRecording();", _
  "        if (IsPlaying) return;", _
  "        lock (events) { if (events.Count == 0) return; }", _
  "        if (speed <= 0) speed = 1;", _
  "        stopPlay = false;", _
  "        InstallKeyboardHook(); // para poder detener con los atajos", _
  "        IsPlaying = true;" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "        double sp = speed;", _
  "        playThread = new Thread(delegate() { PlayLoop(times, sp); });", _
  "        playThread.IsBackground = true;", _
  "        playThread.Start();", _
  "    }", _
  "", _
  "    // Temporizacion absoluta: cada evento se programa respecto al inicio de la", _
  "    // reproduccion (no acumula retraso) y con resolucion de 1 ms (timeBeginPeriod).", _
  "    static void PlayLoop(int times, double speed)", _
  "    {", _
  "        List<RecEvent> snapshot;", _
  "        lock (events) { snapshot = new List<RecEvent>(events); }", _
  "        int loops = 0;", _
  "        timeBeginPeriod(1);", _
  "        try", _
  "        {", _
  "            while (!stopPlay && (times <= 0 || loops < times))", _
  "            {", _
  "                Stopwatch pbWatch = Stopwatch.StartNew();", _
  "                foreach (RecEvent ev in snapshot)", _
  "                {", _
  "                    long target = (long)(ev.Ticks / speed);", _
  "                    while (!stopPlay)", _
  "                    {", _
  "                        long remaining = target - pbWatch.ElapsedMilliseconds;", _
  "                        if (remaining <= 0) break;", _
  "                        if (remaining > 2) Thread.Sleep((int)Math.Min(remaining - 1, 10));", _
  "                        else Thread.SpinWait(150);", _
  "                    }", _
  "                    if (stopPlay) return;", _
  "                    Dispatch(ev);", _
  "                }", _
  "                loops++;", _
  "                if (times <= 0) Thread.Sleep(150);", _
  "            }", _
  "        }", _
  "        finally", _
  "        {", _
  "            timeEndPeriod(1);", _
  "            IsPlaying = false;", _
  "        }", _
  "    }", _
  "", _
  "    static bool IsExtendedKey(int vk)", _
  "    {", _
  "        // flechas, inicio/fin, insert/supr, page up/down, teclas win, numpad divide, ctrl/alt derechos", _
  "        return (vk >= 0x21 && vk <= 0x28) || vk == 0x2D || vk == 0x2E || (vk >= 0x5B && vk <= 0x5D)", _
  "            || vk == 0x6F || vk == 0x90 || vk == 0xA3 || vk == 0xA5;", _
  "    }", _
  "" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "    static void Dispatch(RecEvent ev)", _
  "    {", _
  "        INPUT[] arr = new INPUT[1];", _
  "        switch (ev.Type)", _
  "        {", _
  "            case 0:", _
  "                arr[0].type = INPUT_KEYBOARD;", _
  "                arr[0].u.ki.wVk = (short)ev.Data;", _
  "                arr[0].u.ki.dwFlags = IsExtendedKey(ev.Data) ? KEYEVENTF_EXTENDEDKEY : 0;", _
  "                break;", _
  "            case 1:", _
  "                arr[0].type = INPUT_KEYBOARD;", _
  "                arr[0].u.ki.wVk = (short)ev.Data;", _
  "                arr[0].u.ki.dwFlags = KEYEVENTF_KEYUP | (IsExtendedKey(ev.Data) ? KEYEVENTF_EXTENDEDKEY : 0);", _
  "                break;", _
  "            case 4:", _
  "                SetCursorPos(ev.X, ev.Y);", _
  "                return;", _
  "            case 2:", _
  "                if (IsOnSelf(ev.X, ev.Y)) return;", _
  "                SetCursorPos(ev.X, ev.Y);", _
  "                arr[0].type = INPUT_MOUSE;", _
  "                arr[0].u.mi.dwFlags = ev.Data == 0 ? MOUSEEVENTF_LEFTDOWN : (ev.Data == 1 ? MOUSEEVENTF_RIGHTDOWN : MOUSEEVENTF_MIDDLEDOWN);", _
  "                break;", _
  "            case 3:", _
  "                if (IsOnSelf(ev.X, ev.Y)) return;", _
  "                arr[0].type = INPUT_MOUSE;", _
  "                arr[0].u.mi.dwFlags = ev.Data == 0 ? MOUSEEVENTF_LEFTUP : (ev.Data == 1 ? MOUSEEVENTF_RIGHTUP : MOUSEEVENTF_MIDDLEUP);", _
  "                break;", _
  "            case 5:", _
  "                if (IsOnSelf(ev.X, ev.Y)) return;", _
  "                arr[0].type = INPUT_MOUSE;", _
  "                arr[0].u.mi.dwFlags = MOUSEEVENTF_WHEEL;", _
  "                arr[0].u.mi.mouseData = ev.Data;", _
  "                break;", _
  "            default:", _
  "                return;", _
  "        }", _
  "        SendInput(1, arr, Marshal.SizeOf(typeof(INPUT)));", _
  "    }", _
  "", _
  "    public static void StopPlayback()", _
  "    {", _
  "        stopPlay = true;", _
  "    }", _
  "", _
  "    // ---------- guardar / cargar ----------", _
  "    public static void SaveMacro(string path)", _
  "    {", _
  "        List<RecEvent> snapshot;" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "        lock (events) { snapshot = new List<RecEvent>(events); }", _
  "        using (StreamWriter sw = new StreamWriter(path))", _
  "        {", _
  "            sw.WriteLine(""# MiniTask macro v1"");", _
  "            foreach (RecEvent ev in snapshot)", _
  "                sw.WriteLine(ev.Ticks + ""|"" + ev.Type + ""|"" + ev.X + ""|"" + ev.Y + ""|"" + ev.Data);", _
  "        }", _
  "    }", _
  "", _
  "    public static int LoadMacro(string path)", _
  "    {", _
  "        if (IsRecording) StopRecording();", _
  "        if (IsPlaying) StopPlayback();", _
  "        List<RecEvent> loaded = new List<RecEvent>();", _
  "        foreach (string line in File.ReadAllLines(path))", _
  "        {", _
  "            if (line.Length == 0 || line[0] == '#') continue;", _
  "            string[] parts = line.Split('|');", _
  "            if (parts.Length != 5) continue;", _
  "            RecEvent ev = new RecEvent();", _
  "            ev.Ticks = long.Parse(parts[0]);", _
  "            ev.Type = int.Parse(parts[1]);", _
  "            ev.X = int.Parse(parts[2]);", _
  "            ev.Y = int.Parse(parts[3]);", _
  "            ev.Data = int.Parse(parts[4]);", _
  "            loaded.Add(ev);", _
  "        }", _
  "        lock (events) { events.Clear(); events.AddRange(loaded); }", _
  "        return loaded.Count;", _
  "    }", _
  "}", _
  "'@", _
  "if (-not ('MacroEngine' -as [type])) { Add-Type -TypeDefinition $macroCode }", _
  "[MacroEngine]::MakeDpiAware()", _
  "", _
  "# ---------- Interfaz ----------", _
  "[System.Windows.Forms.Application]::EnableVisualStyles()", _
  "", _
  "# Icono de la app (ICO en base64 para que todo siga siendo un unico archivo)", _
  "$iconB64 = 'AAABAAEAICAQAAAAAADoAgAAFgAAACgAAAAgAAAAQAAAAAEABAAAAAAAgAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAACAAAAAgIAAgAAAAIAAgACAgAAAgICAAMDAwAAAAP8AAP8AAAD//wD/AAAA/wD/AP//AAD///8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABHdAADMAATMQAAAAAAAAAAeIcAN3MAN3MAAAAAAAAAAHiHADdzADdzAAAAAAAAAAB4hwA3cwA3cwAAAAAAAAAAeIcAN3MAN3MAAAAAAAAAAHiHADdzADdzAAAAAAAAAAB4hwA3cwA3cwAAAAAAAAAAeIcAN3MAN3MAAAAAAAAAAHiHADdzABMxAAAAAAAAAAB4hwA3cwAAAAAAAAAAAAAAeIcAN3MAAAAAAAAAAAAAAHiHADdzAAAAAAAAAAAAAAB4hwADMAAAAAAAAAAAAAAAeIcAAAAAAAAAAAAAAAAAAHiHAAAAAAAAAAAAAAAAAAB4hwAAAAAAAAAAAAAAAAAAR3QAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAAAABwAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAIAAAACAAAAAgAAAAMAAAAHgAAAD/////w=='", _
  "", _
  "$colBg      = [System.Drawing.Color]::FromArgb(24, 24, 24)", _
  "$colSurface = [System.Drawing.Color]::FromArgb(31, 31, 31)", _
  "$colHover   = [System.Drawing.Color]::FromArgb(38, 38, 38)", _
  "$colText    = [System.Drawing.Color]::FromArgb(224, 224, 224)", _
  "$colMuted   = [System.Drawing.Color]::FromArgb(130, 130, 130)", _
  "$colRed     = [System.Drawing.Color]::FromArgb(220, 120, 120)", _
  "$colGreen   = [System.Drawing.Color]::FromArgb(140, 200, 140)", _
  "", _
  "$form = New-Object System.Windows.Forms.Form" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "$form.Text = 'MiniTask'", _
  "$form.Size = New-Object System.Drawing.Size(580, 340)", _
  "$form.FormBorderStyle = 'FixedSingle'", _
  "$form.MaximizeBox = $false", _
  "$form.StartPosition = 'CenterScreen'", _
  "$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)", _
  "$form.BackColor = $colBg", _
  "$form.ForeColor = $colText", _
  "try {", _
  "    $script:iconStream = New-Object IO.MemoryStream (, [Convert]::FromBase64String($iconB64))", _
  "    $form.Icon = New-Object System.Drawing.Icon($script:iconStream)", _
  "} catch { }", _
  "", _
  "$layout = New-Object System.Windows.Forms.TableLayoutPanel", _
  "$layout.Dock = 'Fill'", _
  "$layout.ColumnCount = 1", _
  "$layout.Padding = New-Object System.Windows.Forms.Padding(24, 16, 24, 12)", _
  "$layout.RowCount = 6", _
  "$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Absolute, 38))) | Out-Null", _
  "$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Absolute, 44))) | Out-Null", _
  "$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Absolute, 38))) | Out-Null", _
  "$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Absolute, 38))) | Out-Null", _
  "$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Absolute, 38))) | Out-Null", _
  "$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle ([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null", _
  "$form.Controls.Add($layout)", _
  "", _
  "# ----- Estado -----", _
  "$statusRow = New-Object System.Windows.Forms.TableLayoutPanel", _
  "$statusRow.Dock = 'Fill'", _
  "$statusRow.ColumnCount = 2", _
  "$statusRow.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle ([System.Windows.Forms.SizeType]::Percent, 60))) | Out-Null", _
  "$statusRow.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle ([System.Windows.Forms.SizeType]::Percent, 40))) | Out-Null", _
  "$layout.Controls.Add($statusRow, 0, 0)", _
  "", _
  "$lblStatus = New-Object System.Windows.Forms.Label", _
  "$lblStatus.Text = 'Listo'", _
  "$lblStatus.AutoSize = $true", _
  "$lblStatus.Font = New-Object System.Drawing.Font('Segoe UI', 12)", _
  "$lblStatus.ForeColor = $colMuted", _
  "$statusRow.Controls.Add($lblStatus, 0, 0)", _
  "", _
  "# ----- Botones -----", _
  "$btnRow = New-Object System.Windows.Forms.FlowLayoutPanel", _
  "$btnRow.Dock = 'Fill'", _
  "$btnRow.WrapContents = $false", _
  "$layout.Controls.Add($btnRow, 0, 1)", _
  "", _
  "function New-FlatButton {", _
  "    param([string]$Text, [int]$Width = 128)", _
  "    $b = New-Object System.Windows.Forms.Button" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "    $b.Text = $Text", _
  "    $b.Size = New-Object System.Drawing.Size($Width, 32)", _
  "    $b.FlatStyle = 'Flat'", _
  "    $b.FlatAppearance.BorderSize = 0", _
  "    $b.FlatAppearance.MouseOverBackColor = $colHover", _
  "    $b.FlatAppearance.MouseDownBackColor = $colHover", _
  "    $b.BackColor = $colSurface", _
  "    $b.ForeColor = $colText", _
  "    $b.Margin = New-Object System.Windows.Forms.Padding(0, 2, 8, 0)", _
  "    $b.Cursor = 'Hand'", _
  "    return $b", _
  "}", _
  "", _
  "$btnRec  = New-FlatButton 'Grabar'", _
  "$btnPlay = New-FlatButton 'Reproducir'", _
  "$btnStop = New-FlatButton 'Detener'", _
  "$btnRow.Controls.Add($btnRec)", _
  "$btnRow.Controls.Add($btnPlay)", _
  "$btnRow.Controls.Add($btnStop)", _
  "", _
  "# ----- Opciones -----", _
  "$optRow = New-Object System.Windows.Forms.FlowLayoutPanel", _
  "$optRow.Dock = 'Fill'", _
  "$optRow.WrapContents = $false", _
  "$layout.Controls.Add($optRow, 0, 2)", _
  "", _
  "$chkLoop = New-Object System.Windows.Forms.CheckBox", _
  "$chkLoop.Text = 'Bucle'", _
  "$chkLoop.AutoSize = $true", _
  "$chkLoop.ForeColor = $colText", _
  "$chkLoop.Margin = New-Object System.Windows.Forms.Padding(2, 8, 12, 0)", _
  "$optRow.Controls.Add($chkLoop)", _
  "", _
  "$lblTimes = New-Object System.Windows.Forms.Label", _
  "$lblTimes.Text = 'repeticiones:'", _
  "$lblTimes.AutoSize = $true", _
  "$lblTimes.ForeColor = $colMuted", _
  "$lblTimes.Margin = New-Object System.Windows.Forms.Padding(0, 9, 6, 0)", _
  "$optRow.Controls.Add($lblTimes)", _
  "", _
  "$numTimes = New-Object System.Windows.Forms.NumericUpDown", _
  "$numTimes.Minimum = 1", _
  "$numTimes.Maximum = 100000", _
  "$numTimes.Value = 1", _
  "$numTimes.Width = 64", _
  "$numTimes.BackColor = $colSurface", _
  "$numTimes.ForeColor = $colText", _
  "$numTimes.BorderStyle = 'None'", _
  "$numTimes.Margin = New-Object System.Windows.Forms.Padding(0, 6, 16, 0)", _
  "$optRow.Controls.Add($numTimes)" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "", _
  "$lblSpeed = New-Object System.Windows.Forms.Label", _
  "$lblSpeed.Text = 'velocidad:'", _
  "$lblSpeed.AutoSize = $true", _
  "$lblSpeed.ForeColor = $colMuted", _
  "$lblSpeed.Margin = New-Object System.Windows.Forms.Padding(0, 9, 6, 0)", _
  "$optRow.Controls.Add($lblSpeed)", _
  "", _
  "$numSpeed = New-Object System.Windows.Forms.NumericUpDown", _
  "$numSpeed.DecimalPlaces = 2", _
  "$numSpeed.Increment = 0.25", _
  "$numSpeed.Minimum = 0.25", _
  "$numSpeed.Maximum = 4", _
  "$numSpeed.Value = 1", _
  "$numSpeed.Width = 64", _
  "$numSpeed.BackColor = $colSurface", _
  "$numSpeed.ForeColor = $colText", _
  "$numSpeed.BorderStyle = 'None'", _
  "$numSpeed.Margin = New-Object System.Windows.Forms.Padding(0, 6, 6, 0)", _
  "$optRow.Controls.Add($numSpeed)", _
  "", _
  "$lblSpeedX = New-Object System.Windows.Forms.Label", _
  "$lblSpeedX.Text = 'x'", _
  "$lblSpeedX.AutoSize = $true", _
  "$lblSpeedX.ForeColor = $colMuted", _
  "$lblSpeedX.Margin = New-Object System.Windows.Forms.Padding(0, 9, 0, 0)", _
  "$optRow.Controls.Add($lblSpeedX)", _
  "", _
  "# ----- Atajos -----", _
  "$keyRow = New-Object System.Windows.Forms.FlowLayoutPanel", _
  "$keyRow.Dock = 'Fill'", _
  "$keyRow.WrapContents = $false", _
  "$layout.Controls.Add($keyRow, 0, 3)", _
  "", _
  "function New-KeyLabel {", _
  "    param([string]$Text)", _
  "    $l = New-Object System.Windows.Forms.Label", _
  "    $l.Text = $Text", _
  "    $l.AutoSize = $true", _
  "    $l.ForeColor = $colMuted", _
  "    $l.Margin = New-Object System.Windows.Forms.Padding(0, 9, 6, 0)", _
  "    return $l", _
  "}", _
  "", _
  "function New-KeyCapture {", _
  "    param([int]$Vk)", _
  "    $tb = New-Object System.Windows.Forms.TextBox", _
  "    $tb.ReadOnly = $true", _
  "    $tb.Width = 54", _
  "    $tb.TextAlign = 'Center'" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "    $tb.ShortcutsEnabled = $false", _
  "    $tb.BackColor = $colSurface", _
  "    $tb.ForeColor = $colText", _
  "    $tb.BorderStyle = 'None'", _
  "    $tb.Margin = New-Object System.Windows.Forms.Padding(0, 5, 8, 0)", _
  "    $tb.Tag = $Vk", _
  "    $tb.Text = ([System.Windows.Forms.Keys]$Vk).ToString()", _
  "    return $tb", _
  "}", _
  "", _
  "$lblKeys = New-KeyLabel 'atajos:'", _
  "$keyRow.Controls.Add($lblKeys)", _
  "$keyRow.Controls.Add((New-KeyLabel 'grabar'))", _
  "$keyRec = New-KeyCapture 120   # F9", _
  "$keyRow.Controls.Add($keyRec)", _
  "$keyRow.Controls.Add((New-KeyLabel 'reproducir'))", _
  "$keyPlay = New-KeyCapture 121  # F10", _
  "$keyRow.Controls.Add($keyPlay)", _
  "$keyRow.Controls.Add((New-KeyLabel 'bucle'))", _
  "$keyLoop = New-KeyCapture 122  # F11", _
  "$keyRow.Controls.Add($keyLoop)", _
  "$keyRow.Controls.Add((New-KeyLabel 'detener'))", _
  "$keyStop = New-KeyCapture 123  # F12", _
  "$keyRow.Controls.Add($keyStop)", _
  "", _
  "# ----- Archivos -----", _
  "$fileRow = New-Object System.Windows.Forms.FlowLayoutPanel", _
  "$fileRow.Dock = 'Fill'", _
  "$fileRow.WrapContents = $false", _
  "$layout.Controls.Add($fileRow, 0, 4)", _
  "", _
  "$btnSave = New-FlatButton 'Guardar macro'", _
  "$btnLoad = New-FlatButton 'Cargar macro'", _
  "$fileRow.Controls.Add($btnSave)", _
  "$fileRow.Controls.Add($btnLoad)", _
  "", _
  "# ----- Pista inferior -----", _
  "$lblHint = New-Object System.Windows.Forms.Label", _
  "$lblHint.Text = ''", _
  "$lblHint.AutoSize = $true", _
  "$lblHint.ForeColor = $colMuted", _
  "$lblHint.Font = New-Object System.Drawing.Font('Segoe UI', 8)", _
  "$lblHint.Margin = New-Object System.Windows.Forms.Padding(2, 6, 0, 0)", _
  "$layout.Controls.Add($lblHint, 0, 5)", _
  "", _
  "# ---------- Logica ----------", _
  "$script:keyBoxes = @($keyRec, $keyPlay, $keyLoop, $keyStop)", _
  "$script:keyMap = @{", _
  "    $keyRec  = 'RecordKey'", _
  "    $keyPlay = 'PlayKey'" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "    $keyLoop = 'LoopKey'", _
  "    $keyStop = 'StopKey'", _
  "}", _
  "", _
  "function Update-Hint {", _
  "    $lblHint.Text = ('{0} grabar / parar  -  {1} reproducir / parar  -  {2} bucle / parar  -  {3} detener' -f $keyRec.Text, $keyPlay.Text, $keyLoop.Text, $keyStop.Text)", _
  "}", _
  "", _
  "$captureHandler = {", _
  "    param($sender, $e)", _
  "    $e.SuppressKeyPress = $true", _
  "    if (-not [MacroEngine]::CaptureMode) { return }", _
  "    $vk = $e.KeyValue", _
  "    # modificadores solos no valen como atajo", _
  "    if ($vk -eq 16 -or $vk -eq 17 -or $vk -eq 18 -or ($vk -ge 160 -and $vk -le 165) -or $vk -eq 91 -or $vk -eq 92) {", _
  "        $lblHint.Text = 'Esa tecla es solo un modificador; elige otra.'", _
  "        return", _
  "    }", _
  "    foreach ($other in $script:keyBoxes) {", _
  "        if ($other -ne $sender -and [int]$other.Tag -eq $vk) {", _
  "            $lblHint.Text = 'Esa tecla ya esta en uso por otro atajo.'", _
  "            return", _
  "        }", _
  "    }", _
  "    $sender.Tag = $vk", _
  "    $sender.Text = ([System.Windows.Forms.Keys]$vk).ToString()", _
  "    switch ($script:keyMap[$sender]) {", _
  "        'RecordKey' { [MacroEngine]::RecordKey = $vk }", _
  "        'PlayKey'   { [MacroEngine]::PlayKey = $vk }", _
  "        'LoopKey'   { [MacroEngine]::LoopKey = $vk }", _
  "        'StopKey'   { [MacroEngine]::StopKey = $vk }", _
  "    }", _
  "    Update-Hint", _
  "    # captura terminada: desarmar y soltar el foco para que no siga ""esperando escritura""", _
  "    [MacroEngine]::CaptureMode = $false", _
  "    try { $form.ActiveControl = $null } catch { }", _
  "}", _
  "foreach ($box in $script:keyBoxes) {", _
  "    $box.add_KeyDown($captureHandler)", _
  "    $box.add_Enter({ [MacroEngine]::CaptureMode = $true })", _
  "    $box.add_Leave({", _
  "        [MacroEngine]::CaptureMode = $false", _
  "        Update-Hint", _
  "    })", _
  "}", _
  "", _
  "$btnRec.add_Click({", _
  "    if ([MacroEngine]::IsRecording) {", _
  "        [MacroEngine]::StopRecording()", _
  "    } else {" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "        if (-not [MacroEngine]::StartRecording()) {", _
  "            [System.Windows.Forms.MessageBox]::Show('No se pudo instalar el hook de entrada.', 'MiniTask', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null", _
  "        }", _
  "    }", _
  "})", _
  "", _
  "$btnPlay.add_Click({", _
  "    if ([MacroEngine]::IsPlaying) { [MacroEngine]::StopPlayback(); return }", _
  "    $times = 1", _
  "    if ($chkLoop.Checked) { $times = 0 } else { $times = [int]$numTimes.Value }", _
  "    [MacroEngine]::Play($times, [double]$numSpeed.Value)", _
  "})", _
  "", _
  "$btnStop.add_Click({", _
  "    [MacroEngine]::StopRecording()", _
  "    [MacroEngine]::StopPlayback()", _
  "})", _
  "", _
  "$btnSave.add_Click({", _
  "    $dlg = New-Object System.Windows.Forms.SaveFileDialog", _
  "    $dlg.Filter = 'Macro MiniTask (*.mrec)|*.mrec|Todos los archivos (*.*)|*.*'", _
  "    $dlg.FileName = 'macro.mrec'", _
  "    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {", _
  "        [MacroEngine]::SaveMacro($dlg.FileName)", _
  "    }", _
  "})", _
  "", _
  "$btnLoad.add_Click({", _
  "    $dlg = New-Object System.Windows.Forms.OpenFileDialog", _
  "    $dlg.Filter = 'Macro MiniTask (*.mrec)|*.mrec|Todos los archivos (*.*)|*.*'", _
  "    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {", _
  "        [MacroEngine]::LoadMacro($dlg.FileName) | Out-Null", _
  "    }", _
  "})", _
  "", _
  "$timer = New-Object System.Windows.Forms.Timer", _
  "$timer.Interval = 250", _
  "$timer.add_Tick({", _
  "    if ([MacroEngine]::IsRecording) {", _
  "        $lblStatus.Text = 'Grabando...'", _
  "        $lblStatus.ForeColor = $colRed", _
  "    } elseif ([MacroEngine]::IsPlaying) {", _
  "        $lblStatus.Text = 'Reproduciendo...'", _
  "        $lblStatus.ForeColor = $colGreen", _
  "    } else {", _
  "        $lblStatus.Text = 'Listo'", _
  "        $lblStatus.ForeColor = $colMuted", _
  "    }", _
  "})", _
  "$timer.Start()" _
), vbCrLf) & vbCrLf
data = data & Join(Array( _
  "", _
  "$form.add_Load({", _
  "    [MacroEngine]::SelfWindow = $form.Handle", _
  "    [MacroEngine]::InstallHotkeyHook()", _
  "    [MacroEngine]::DefaultSpeed = [double]$numSpeed.Value", _
  "    Update-Hint", _
  "})", _
  "", _
  "$numSpeed.add_ValueChanged({ [MacroEngine]::DefaultSpeed = [double]$numSpeed.Value })", _
  "", _
  "$form.add_FormClosed({", _
  "    $timer.Stop()", _
  "    [MacroEngine]::StopRecording()", _
  "    [MacroEngine]::StopPlayback()", _
  "})", _
  "", _
  "$form.ShowDialog() | Out-Null" _
), vbCrLf) & vbCrLf
tmp = fso.GetSpecialFolder(2) & "\MiniTask.ps1"
Set f = fso.CreateTextFile(tmp, True, True)
f.Write data
f.Close
exe = fso.GetSpecialFolder(2) & "\MiniTask.exe"
If Not fso.FileExists(exe) Then
    fso.CopyFile sh.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe", exe, True
End If
sh.Run """" & exe & """ -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & tmp & """", 0, False
