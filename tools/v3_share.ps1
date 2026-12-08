<#
.SYNOPSIS
    Heltec V3 / ESP32 Remote Serial Bridge for stock Windows (PowerShell 5.1+, zero Python/deps).
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\v3_share.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\v3_share.ps1 -Port COM5 -Token <TOKEN>
#>
param(
    [string]$Port = "",
    [string]$Url = "",
    [string]$Token = "",
    [int]$Baud = 115200,
    [switch]$NoEspReset
)

# =============================================================================
# Pre-configured relay settings
# =============================================================================
$DEFAULT_URL   = "wss://agent.ommesh.ru/serial-relay/agent"
$DEFAULT_TOKEN = ""

try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
try { [Console]::InputEncoding  = [System.Text.Encoding]::UTF8 } catch {}

# Ensure TLS 1.2+ on Windows PowerShell 5.1 (.NET Framework 4.x)
try {
    [System.Net.ServicePointManager]::SecurityProtocol = (
        [System.Net.ServicePointManager]::SecurityProtocol -bor
        [System.Net.SecurityProtocolType]::Tls12
    )
} catch {}

if (-not $Port -and $env:V3_ARG_PORT)   { $Port  = $env:V3_ARG_PORT }
if (-not $Url  -and $env:V3_SHARE_URL)  { $Url   = $env:V3_SHARE_URL }
if (-not $Token -and $env:V3_SHARE_TOKEN) { $Token = $env:V3_SHARE_TOKEN }
if (-not $Url)   { $Url   = $DEFAULT_URL }
if (-not $Token) { $Token = $DEFAULT_TOKEN }

$CSharpCode = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Ports;
using System.Net.WebSockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace OmmeshSerialBridge
{
    public interface ISerialDevice : IDisposable
    {
        int BaudRate { get; set; }
        int DataBits { get; set; }
        Parity Parity { get; set; }
        StopBits StopBits { get; set; }
        Handshake Handshake { get; set; }
        bool DtrEnable { get; set; }
        bool RtsEnable { get; set; }
        bool BreakState { get; set; }
        bool CtsHolding { get; }
        bool DsrHolding { get; }
        bool CDHolding { get; }
        int BytesToRead { get; }
        int Read(byte[] buffer, int offset, int count);
        void Write(byte[] buffer, int offset, int count);
        void DiscardInBuffer();
        void DiscardOutBuffer();
    }

    public sealed class RealSerialDevice : ISerialDevice
    {
        private readonly SerialPort _sp;

        public RealSerialDevice(string portName, int baudRate)
        {
            _sp = new SerialPort(portName, baudRate, Parity.None, 8, StopBits.One);
            _sp.Handshake = Handshake.None;
            _sp.ReadTimeout = 200;
            _sp.WriteTimeout = 3000;
            _sp.ReadBufferSize = 65536;
            _sp.WriteBufferSize = 65536;
            _sp.DtrEnable = false;
            _sp.RtsEnable = false;
            _sp.Open();
        }

        public int BaudRate { get { return _sp.BaudRate; } set { _sp.BaudRate = value; } }
        public int DataBits { get { return _sp.DataBits; } set { _sp.DataBits = value; } }
        public Parity Parity { get { return _sp.Parity; } set { _sp.Parity = value; } }
        public StopBits StopBits { get { return _sp.StopBits; } set { _sp.StopBits = value; } }
        public Handshake Handshake { get { return _sp.Handshake; } set { _sp.Handshake = value; } }
        public bool DtrEnable { get { return _sp.DtrEnable; } set { _sp.DtrEnable = value; } }
        public bool RtsEnable { get { return _sp.RtsEnable; } set { _sp.RtsEnable = value; } }
        public bool BreakState { get { return _sp.BreakState; } set { _sp.BreakState = value; } }
        public bool CtsHolding { get { return _sp.CtsHolding; } }
        public bool DsrHolding { get { return _sp.DsrHolding; } }
        public bool CDHolding { get { return _sp.CDHolding; } }
        public int BytesToRead { get { return _sp.BytesToRead; } }

        public int Read(byte[] buffer, int offset, int count)
        {
            try { return _sp.Read(buffer, offset, count); }
            catch (TimeoutException) { return 0; }
        }

        public void Write(byte[] buffer, int offset, int count)
        {
            _sp.Write(buffer, offset, count);
        }

        public void DiscardInBuffer() { try { _sp.DiscardInBuffer(); } catch {} }
        public void DiscardOutBuffer() { try { _sp.DiscardOutBuffer(); } catch {} }

        public void Dispose()
        {
            try { _sp.DtrEnable = false; } catch {}
            try { _sp.RtsEnable = false; } catch {}
            try { if (_sp.IsOpen) _sp.Close(); } catch {}
            try { _sp.Dispose(); } catch {}
        }
    }

    internal sealed class Rfc2217Session
    {
        private const byte IAC  = 255;
        private const byte DONT = 254;
        private const byte DO   = 253;
        private const byte WONT = 252;
        private const byte WILL = 251;
        private const byte SB   = 250;
        private const byte SE   = 240;

        private const byte OPT_BINARY   = 0;
        private const byte OPT_ECHO     = 1;
        private const byte OPT_SGA      = 3;
        private const byte OPT_COM_PORT = 44;

        private const byte SET_BAUDRATE        = 1;
        private const byte SET_DATASIZE        = 2;
        private const byte SET_PARITY          = 3;
        private const byte SET_STOPSIZE        = 4;
        private const byte SET_CONTROL         = 5;
        private const byte NOTIFY_LINESTATE    = 6;
        private const byte NOTIFY_MODEMSTATE   = 7;
        private const byte FLOWCONTROL_SUSPEND = 8;
        private const byte FLOWCONTROL_RESUME  = 9;
        private const byte SET_LINESTATE_MASK  = 10;
        private const byte SET_MODEMSTATE_MASK = 11;
        private const byte PURGE_DATA          = 12;

        private const byte SRV_OFFSET = 100;

        private readonly ISerialDevice _ser;
        private readonly Action<byte[]> _sendNet;
        private readonly Action _onSerialError;
        private readonly bool _espReset;

        private volatile bool _alive = true;
        private bool _isDownloadMode = false;
        private bool _rtsWasOn = false;

        // Telnet parser state
        private int _mode = 0; // 0=normal, 1=iac, 2=cmd(DO/DONT/WILL/WONT), 3=sb, 4=sb_iac
        private byte _pendingCmd = 0;
        private readonly List<byte> _sbBuf = new List<byte>(64);
        private readonly HashSet<int> _sentWill = new HashSet<int>();
        private readonly HashSet<int> _sentDo = new HashSet<int>();

        private readonly Thread _readThread;

        public Rfc2217Session(ISerialDevice ser, Action<byte[]> sendNet, Action onSerialError, bool espReset)
        {
            _ser = ser;
            _sendNet = sendNet;
            _onSerialError = onSerialError;
            _espReset = espReset;

            // Send initial Telnet/RFC2217 negotiation (matches pyserial PortManager)
            SendOption(WILL, OPT_ECHO);
            SendOption(WILL, OPT_SGA);
            SendOption(DO,   OPT_BINARY);
            SendOption(WILL, OPT_COM_PORT);

            _readThread = new Thread(ReaderLoop);
            _readThread.IsBackground = true;
            _readThread.Name = "serial->ws";
            _readThread.Start();
        }

        private void SendOption(byte cmd, byte opt)
        {
            if (cmd == WILL)
            {
                if (!_sentWill.Add(opt)) return;
            }
            else if (cmd == DO)
            {
                if (!_sentDo.Add(opt)) return;
            }
            _sendNet(new byte[] { IAC, cmd, opt });
        }

        private void SendSubnegotiation(byte cmd, byte[] value)
        {
            var buf = new List<byte>(8 + value.Length * 2);
            buf.Add(IAC);
            buf.Add(SB);
            buf.Add(OPT_COM_PORT);
            buf.Add(cmd);
            for (int i = 0; i < value.Length; i++)
            {
                byte b = value[i];
                buf.Add(b);
                if (b == IAC) buf.Add(IAC);
            }
            buf.Add(IAC);
            buf.Add(SE);
            _sendNet(buf.ToArray());
        }

        private void EspDownloadReset()
        {
            try
            {
                _ser.DtrEnable = false; // IO0=HIGH
                _ser.RtsEnable = true;  // EN=LOW
                Thread.Sleep(100);
                _ser.DtrEnable = true;  // IO0=LOW
                _ser.RtsEnable = false; // EN=HIGH
                Thread.Sleep(50);
                _ser.DtrEnable = false; // IO0=HIGH
            }
            catch {}
        }

        private void EspHardReset()
        {
            try
            {
                _ser.RtsEnable = true;  // EN=LOW
                Thread.Sleep(100);
                _ser.RtsEnable = false; // EN=HIGH
            }
            catch {}
        }

        private void HandleTelnetCmd(byte cmd, byte opt)
        {
            bool supported = (opt == OPT_BINARY || opt == OPT_ECHO || opt == OPT_SGA || opt == OPT_COM_PORT);
            if (cmd == DO)
            {
                if (supported) SendOption(WILL, opt);
                else _sendNet(new byte[] { IAC, WONT, opt });
            }
            else if (cmd == WILL)
            {
                if (supported) SendOption(DO, opt);
                else _sendNet(new byte[] { IAC, DONT, opt });
            }
        }

        private byte MapParityToRfc(Parity p)
        {
            switch (p)
            {
                case Parity.None:  return 1;
                case Parity.Odd:   return 2;
                case Parity.Even:  return 3;
                case Parity.Mark:  return 4;
                case Parity.Space: return 5;
                default:           return 1;
            }
        }

        private byte MapStopToRfc(StopBits s)
        {
            switch (s)
            {
                case StopBits.One:          return 1;
                case StopBits.Two:          return 2;
                case StopBits.OnePointFive: return 3;
                default:                    return 1;
            }
        }

        private byte GetModemStateByte()
        {
            byte m = 0;
            try
            {
                if (_ser.CtsHolding) m |= 0x10;
                if (_ser.DsrHolding) m |= 0x20;
                if (_ser.CDHolding)  m |= 0x80;
            }
            catch {}
            return m;
        }

        private void HandleSubnegotiation()
        {
            if (_sbBuf.Count < 2 || _sbBuf[0] != OPT_COM_PORT) return;
            byte sub = _sbBuf[1];

            if (sub == SET_BAUDRATE && _sbBuf.Count >= 6)
            {
                uint baud = ((uint)_sbBuf[2] << 24) | ((uint)_sbBuf[3] << 16) | ((uint)_sbBuf[4] << 8) | _sbBuf[5];
                if (baud != 0)
                {
                    try { _ser.BaudRate = (int)baud; } catch {}
                }
                uint cur = (uint)_ser.BaudRate;
                SendSubnegotiation((byte)(SET_BAUDRATE + SRV_OFFSET), new byte[] {
                    (byte)((cur >> 24) & 0xFF), (byte)((cur >> 16) & 0xFF),
                    (byte)((cur >> 8) & 0xFF),  (byte)(cur & 0xFF)
                });
            }
            else if (sub == SET_DATASIZE && _sbBuf.Count >= 3)
            {
                byte ds = _sbBuf[2];
                if (ds != 0)
                {
                    try { _ser.DataBits = ds; } catch {}
                }
                SendSubnegotiation((byte)(SET_DATASIZE + SRV_OFFSET), new byte[] { (byte)_ser.DataBits });
            }
            else if (sub == SET_PARITY && _sbBuf.Count >= 3)
            {
                byte pv = _sbBuf[2];
                if (pv != 0)
                {
                    try
                    {
                        if (pv == 1) _ser.Parity = Parity.None;
                        else if (pv == 2) _ser.Parity = Parity.Odd;
                        else if (pv == 3) _ser.Parity = Parity.Even;
                        else if (pv == 4) _ser.Parity = Parity.Mark;
                        else if (pv == 5) _ser.Parity = Parity.Space;
                    }
                    catch {}
                }
                SendSubnegotiation((byte)(SET_PARITY + SRV_OFFSET), new byte[] { MapParityToRfc(_ser.Parity) });
            }
            else if (sub == SET_STOPSIZE && _sbBuf.Count >= 3)
            {
                byte sv = _sbBuf[2];
                if (sv != 0)
                {
                    try
                    {
                        if (sv == 1) _ser.StopBits = StopBits.One;
                        else if (sv == 2) _ser.StopBits = StopBits.Two;
                        else if (sv == 3) _ser.StopBits = StopBits.OnePointFive;
                    }
                    catch {}
                }
                SendSubnegotiation((byte)(SET_STOPSIZE + SRV_OFFSET), new byte[] { MapStopToRfc(_ser.StopBits) });
            }
            else if (sub == SET_CONTROL && _sbBuf.Count >= 3)
            {
                byte ctrl = _sbBuf[2];
                byte reply = ctrl;
                if (ctrl == 0)
                {
                    if (_ser.Handshake == Handshake.XOnXOff) reply = 2;
                    else if (_ser.Handshake == Handshake.RequestToSend) reply = 3;
                    else reply = 1;
                }
                else if (ctrl == 1) { try { _ser.Handshake = Handshake.None; } catch {} }
                else if (ctrl == 2) { try { _ser.Handshake = Handshake.XOnXOff; } catch {} }
                else if (ctrl == 3) { try { _ser.Handshake = Handshake.RequestToSend; } catch {} }
                else if (ctrl == 4) { reply = _ser.BreakState ? (byte)5 : (byte)6; }
                else if (ctrl == 5) { try { _ser.BreakState = true; } catch {} }
                else if (ctrl == 6) { try { _ser.BreakState = false; } catch {} }
                else if (ctrl == 7) { reply = _ser.DtrEnable ? (byte)8 : (byte)9; }
                else if (ctrl == 8) // DTR ON
                {
                    if (_espReset)
                    {
                        if (!_isDownloadMode)
                        {
                            _isDownloadMode = true;
                            _rtsWasOn = false;
                            Console.WriteLine("[RST] Перевод ESP32 в режим прошивки (Download Mode)");
                            ThreadPool.QueueUserWorkItem(delegate { EspDownloadReset(); });
                        }
                    }
                    else { try { _ser.DtrEnable = true; } catch {} }
                }
                else if (ctrl == 9) // DTR OFF
                {
                    _isDownloadMode = false;
                    try { _ser.DtrEnable = false; } catch {}
                }
                else if (ctrl == 10) { reply = _ser.RtsEnable ? (byte)11 : (byte)12; }
                else if (ctrl == 11) // RTS ON
                {
                    if (_espReset)
                    {
                        if (!_isDownloadMode) _rtsWasOn = true;
                    }
                    else { try { _ser.RtsEnable = true; } catch {} }
                }
                else if (ctrl == 12) // RTS OFF
                {
                    if (_espReset)
                    {
                        if (!_isDownloadMode)
                        {
                            if (_rtsWasOn)
                            {
                                _rtsWasOn = false;
                                Console.WriteLine("[RST] Выполнен Hard Reset платы (перезапуск прошивки)");
                                ThreadPool.QueueUserWorkItem(delegate { EspHardReset(); });
                            }
                            else
                            {
                                try { _ser.RtsEnable = false; } catch {}
                            }
                        }
                    }
                    else { try { _ser.RtsEnable = false; } catch {} }
                }
                SendSubnegotiation((byte)(SET_CONTROL + SRV_OFFSET), new byte[] { reply });
            }
            else if (sub == NOTIFY_LINESTATE)
            {
                SendSubnegotiation((byte)(NOTIFY_LINESTATE + SRV_OFFSET), new byte[] { 0 });
            }
            else if (sub == NOTIFY_MODEMSTATE)
            {
                SendSubnegotiation((byte)(NOTIFY_MODEMSTATE + SRV_OFFSET), new byte[] { GetModemStateByte() });
            }
            else if (sub == PURGE_DATA && _sbBuf.Count >= 3)
            {
                byte pv = _sbBuf[2];
                if (pv == 1 || pv == 3) _ser.DiscardInBuffer();
                if (pv == 2 || pv == 3) _ser.DiscardOutBuffer();
                SendSubnegotiation((byte)(PURGE_DATA + SRV_OFFSET), new byte[] { pv });
            }
        }

        public void OnNetData(byte[] data, int offset, int count)
        {
            if (!_alive || count <= 0) return;
            var outBuf = new List<byte>(count);

            for (int i = offset; i < offset + count; i++)
            {
                byte b = data[i];
                if (_mode == 0)
                {
                    if (b == IAC) _mode = 1;
                    else outBuf.Add(b);
                }
                else if (_mode == 1)
                {
                    if (b == IAC)
                    {
                        outBuf.Add(IAC);
                        _mode = 0;
                    }
                    else if (b == DO || b == DONT || b == WILL || b == WONT)
                    {
                        _pendingCmd = b;
                        _mode = 2;
                    }
                    else if (b == SB)
                    {
                        _sbBuf.Clear();
                        _mode = 3;
                    }
                    else
                    {
                        _mode = 0;
                    }
                }
                else if (_mode == 2)
                {
                    HandleTelnetCmd(_pendingCmd, b);
                    _mode = 0;
                }
                else if (_mode == 3)
                {
                    if (b == IAC) _mode = 4;
                    else if (_sbBuf.Count < 128) _sbBuf.Add(b);
                }
                else if (_mode == 4)
                {
                    if (b == IAC)
                    {
                        if (_sbBuf.Count < 128) _sbBuf.Add(IAC);
                        _mode = 3;
                    }
                    else if (b == SE)
                    {
                        HandleSubnegotiation();
                        _mode = 0;
                    }
                    else
                    {
                        _mode = 0;
                    }
                }
            }

            if (outBuf.Count > 0)
            {
                byte[] raw = outBuf.ToArray();
                _ser.Write(raw, 0, raw.Length);
            }
        }

        private void ReaderLoop()
        {
            var buf = new byte[4096];
            while (_alive)
            {
                try
                {
                    int avail = _ser.BytesToRead;
                    int toRead = (avail > 0) ? Math.Min(avail, buf.Length) : 1;
                    int n = _ser.Read(buf, 0, toRead);
                    if (n > 0)
                    {
                        // Escape 0xFF (Telnet IAC)
                        int extra = 0;
                        for (int i = 0; i < n; i++) if (buf[i] == IAC) extra++;
                        if (extra == 0)
                        {
                            var copy = new byte[n];
                            Buffer.BlockCopy(buf, 0, copy, 0, n);
                            _sendNet(copy);
                        }
                        else
                        {
                            var esc = new byte[n + extra];
                            int j = 0;
                            for (int i = 0; i < n; i++)
                            {
                                byte b = buf[i];
                                esc[j++] = b;
                                if (b == IAC) esc[j++] = IAC;
                            }
                            _sendNet(esc);
                        }
                    }
                }
                catch (Exception ex)
                {
                    if (_alive)
                    {
                        Console.WriteLine("[!] Ошибка чтения COM-порта: " + ex.Message);
                        _alive = false;
                        _onSerialError();
                    }
                    break;
                }
            }
        }

        public void Stop()
        {
            if (!_alive) return;
            _alive = false;
            try { _readThread.Join(1500); } catch {}
        }
    }

    public static class BridgeRunner
    {
        private const byte MSG_OPEN  = 0x01;
        private const byte MSG_DATA  = 0x02;
        private const byte MSG_CLOSE = 0x03;
        private const byte MSG_INFO  = 0x04;

        private static string JsonEscape(string s)
        {
            if (s == null) return "";
            return s.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\r", " ").Replace("\n", " ");
        }

        private static void SendWsBinary(ClientWebSocket ws, SemaphoreSlim sendLock, byte type, byte[] payload, CancellationToken ct)
        {
            var frame = new byte[1 + (payload != null ? payload.Length : 0)];
            frame[0] = type;
            if (payload != null && payload.Length > 0)
                Buffer.BlockCopy(payload, 0, frame, 1, payload.Length);

            sendLock.Wait(ct);
            try
            {
                if (ws.State == WebSocketState.Open)
                {
                    ws.SendAsync(new ArraySegment<byte>(frame), WebSocketMessageType.Binary, true, ct).GetAwaiter().GetResult();
                }
            }
            finally
            {
                sendLock.Release();
            }
        }

        private static byte[] RecvFullMessage(ClientWebSocket ws, byte[] tmpBuf, CancellationToken ct, out WebSocketMessageType msgType)
        {
            using (var ms = new MemoryStream())
            {
                while (true)
                {
                    var res = ws.ReceiveAsync(new ArraySegment<byte>(tmpBuf), ct).GetAwaiter().GetResult();
                    msgType = res.MessageType;
                    if (res.MessageType == WebSocketMessageType.Close) return null;
                    if (res.Count > 0) ms.Write(tmpBuf, 0, res.Count);
                    if (res.EndOfMessage) return ms.ToArray();
                }
            }
        }

        public static void Run(
            ISerialDevice ser,
            string portName,
            string portDesc,
            string baseUrl,
            string token,
            int initialBaud,
            bool espReset,
            CancellationToken stopToken)
        {
            string fullUrl = baseUrl + (baseUrl.Contains("?") ? "&" : "?") + "token=" + Uri.EscapeDataString(token);
            int attempt = 0;

            while (!stopToken.IsCancellationRequested)
            {
                Rfc2217Session session = null;
                var sendLock = new SemaphoreSlim(1, 1);
                var ws = new ClientWebSocket();
                try
                {
                    ws.Options.KeepAliveInterval = TimeSpan.FromSeconds(20);
                    attempt++;
                    if (attempt == 1)
                        Console.WriteLine("[..] Подключение к relay: " + baseUrl);

                    using (var connCts = CancellationTokenSource.CreateLinkedTokenSource(stopToken))
                    {
                        connCts.CancelAfter(TimeSpan.FromSeconds(15));
                        ws.ConnectAsync(new Uri(fullUrl), connCts.Token).GetAwaiter().GetResult();
                    }

                    attempt = 0;
                    Console.WriteLine("[OK] Подключено к relay! Порт " + portName + " готов. Ждём подключения...");
                    Console.WriteLine("     (Не закрывайте это окно. Для выхода нажмите Ctrl+C.)");

                    string infoJson = string.Format(
                        "{{\"port\":\"{0}\",\"desc\":\"{1}\",\"os\":\"Windows-PS\",\"host\":\"{2}\"}}",
                        JsonEscape(portName), JsonEscape(portDesc), JsonEscape(Environment.MachineName));
                    SendWsBinary(ws, sendLock, MSG_INFO, Encoding.UTF8.GetBytes(infoJson), stopToken);

                    var recvBuf = new byte[16384];
                    while (!stopToken.IsCancellationRequested && ws.State == WebSocketState.Open)
                    {
                        WebSocketMessageType mtype;
                        byte[] msg = RecvFullMessage(ws, recvBuf, stopToken, out mtype);
                        if (msg == null) break;
                        if (mtype != WebSocketMessageType.Binary || msg.Length == 0) continue;

                        byte kind = msg[0];
                        if (kind == MSG_OPEN)
                        {
                            if (session != null) { session.Stop(); session = null; }
                            Console.WriteLine("");
                            Console.WriteLine("[>>] Удалённый клиент подключился (прошивка / консоль)");
                            ser.DiscardInBuffer();
                            ser.DiscardOutBuffer();

                            session = new Rfc2217Session(
                                ser,
                                delegate(byte[] d) {
                                    try { SendWsBinary(ws, sendLock, MSG_DATA, d, stopToken); } catch {}
                                },
                                delegate {
                                    try { SendWsBinary(ws, sendLock, MSG_CLOSE, new byte[0], stopToken); } catch {}
                                },
                                espReset);
                        }
                        else if (kind == MSG_DATA)
                        {
                            if (session != null && msg.Length > 1)
                                session.OnNetData(msg, 1, msg.Length - 1);
                        }
                        else if (kind == MSG_CLOSE)
                        {
                            if (session != null) { session.Stop(); session = null; }
                            RestorePort(ser, initialBaud);
                            Console.WriteLine("[<<] Клиент отключился. Порт свободен, ждём следующего подключения...");
                        }
                    }
                }
                catch (OperationCanceledException)
                {
                    break;
                }
                catch (Exception ex)
                {
                    if (!stopToken.IsCancellationRequested)
                    {
                        Exception root = (ex.InnerException != null) ? ex.InnerException : ex;
                        Console.WriteLine("[!] Соединение с relay прервано: " + root.Message);
                    }
                }
                finally
                {
                    if (session != null) { session.Stop(); session = null; }
                    try { ws.Dispose(); } catch {}
                    try { sendLock.Dispose(); } catch {}
                    RestorePort(ser, initialBaud);
                }

                if (stopToken.IsCancellationRequested) break;
                Console.WriteLine("[..] Повторное подключение через 3 сек...");
                try { Task.Delay(3000, stopToken).GetAwaiter().GetResult(); } catch {}
            }
        }

        private static void RestorePort(ISerialDevice ser, int initialBaud)
        {
            try { ser.DtrEnable = false; } catch {}
            try { ser.RtsEnable = false; } catch {}
            try { ser.BaudRate = initialBaud; } catch {}
            try { ser.DataBits = 8; } catch {}
            try { ser.Parity = Parity.None; } catch {}
            try { ser.StopBits = StopBits.One; } catch {}
            try { ser.Handshake = Handshake.None; } catch {}
        }
    }
}
'@

Add-Type -TypeDefinition $CSharpCode -ReferencedAssemblies System.dll, System.Core.dll

function Get-ComPortList {
    $descMap = @{}
    try {
        $pnp = Get-CimInstance -ClassName Win32_PnPEntity -Filter "Name LIKE '%(COM%)'" -ErrorAction Stop
        foreach ($item in $pnp) {
            if ($item.Name -match '\((COM\d+)\)') {
                $descMap[$matches[1].ToUpper()] = $item.Name
            }
        }
    } catch {
        try {
            $pnp = Get-WmiObject -Class Win32_PnPEntity -Filter "Name LIKE '%(COM%)'" -ErrorAction SilentlyContinue
            foreach ($item in $pnp) {
                if ($item.Name -match '\((COM\d+)\)') {
                    $descMap[$matches[1].ToUpper()] = $item.Name
                }
            }
        } catch {}
    }

    $names = [System.IO.Ports.SerialPort]::GetPortNames() | Sort-Object {
        if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 }
    }

    $list = @()
    foreach ($n in $names) {
        $key = $n.ToUpper()
        $d = if ($descMap.ContainsKey($key)) { $descMap[$key] } else { "Serial Port ($n)" }
        $list += [PSCustomObject]@{ Device = $n; Desc = $d }
    }
    return $list
}

function Select-PortInteractive {
    while ($true) {
        $ports = @(Get-ComPortList)
        if ($ports.Count -eq 0) {
            Write-Host ""
            Write-Host "COM-порты не найдены!" -ForegroundColor Yellow
            Write-Host "  1. Подключите Heltec V3 кабелем USB-C (с передачей данных, не только зарядка)."
            Write-Host "  2. Убедитесь, что стоит драйвер Silicon Labs CP210x (обычно ставится Windows Update)."
            $ans = (Read-Host "Нажмите Enter для повторного поиска (или введите COMx / q для выхода)").Trim()
            if ($ans -eq "q" -or $ans -eq "Q") { exit 0 }
            if ($ans) { return [PSCustomObject]@{ Device = $ans.ToUpper(); Desc = "manual" } }
            continue
        }

        Write-Host ""
        Write-Host "Найденные COM-порты:" -ForegroundColor Cyan
        $recIdx = $null
        for ($i = 0; $i -lt $ports.Count; $i++) {
            $num = $i + 1
            $p = $ports[$i]
            $tag = ""
            if ($p.Desc -match 'CP210|Silicon Labs') {
                $tag = "  <-- Heltec V3 (CP210x)"
                if ($null -eq $recIdx) { $recIdx = $num }
            } elseif ($p.Desc -match 'CH340|CH910|USB Serial|Espressif') {
                $tag = "  <-- ESP32 / USB-UART"
                if ($null -eq $recIdx) { $recIdx = $num }
            }
            Write-Host ("  [{0}] {1,-8} {2}{3}" -f $num, $p.Device, $p.Desc, $tag)
        }

        $defIdx = if ($null -ne $recIdx) { $recIdx } elseif ($ports.Count -eq 1) { 1 } else { $null }
        $prompt = if ($null -ne $defIdx) {
            "Выберите номер порта [$defIdx] (Enter = $defIdx, или введите COMx / r - обновить)"
        } else {
            "Выберите номер порта (или введите COMx / r - обновить)"
        }

        Write-Host ""
        $choice = (Read-Host $prompt).Trim()
        if ($choice -eq "r" -or $choice -eq "R") { continue }
        if ($choice -eq "" -and $null -ne $defIdx) { return $ports[$defIdx - 1] }
        $parsedNum = 0
        if ([int]::TryParse($choice, [ref]$parsedNum)) {
            if ($parsedNum -ge 1 -and $parsedNum -le $ports.Count) {
                return $ports[$parsedNum - 1]
            }
            Write-Host "Нет порта под номером $parsedNum." -ForegroundColor Yellow
            continue
        }
        if ($choice) {
            return [PSCustomObject]@{ Device = $choice.ToUpper(); Desc = "manual" }
        }
    }
}

Write-Host "=== Heltec V3 Remote Serial Share (ommesh / PowerShell) ===" -ForegroundColor Green

if (-not $Token) {
    $Token = (Read-Host "Введите код доступа (token)").Trim()
    if (-not $Token) {
        Write-Host "Токен не указан. Выход." -ForegroundColor Red
        exit 1
    }
}

$selected = if ($Port) {
    [PSCustomObject]@{ Device = $Port.ToUpper(); Desc = "" }
} else {
    Select-PortInteractive
}

Write-Host ""
Write-Host "[..] Открываю $($selected.Device)..."
$serialDev = $null
try {
    $serialDev = New-Object OmmeshSerialBridge.RealSerialDevice($selected.Device, $Baud)
} catch {
    $msg = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
    Write-Host "[ОШИБКА] Не удалось открыть порт $($selected.Device): $msg" -ForegroundColor Red
    Write-Host "Проверьте, не занят ли порт другой программой (монитор порта, веб-флешер и т.д.)."
    exit 1
}

Write-Host "[OK] Порт $($selected.Device) открыт." -ForegroundColor Green

$cts = New-Object System.Threading.CancellationTokenSource
try {
    [OmmeshSerialBridge.BridgeRunner]::Run(
        $serialDev,
        $selected.Device,
        $selected.Desc,
        $Url,
        $Token,
        $Baud,
        (-not $NoEspReset.IsPresent),
        $cts.Token
    )
} finally {
    $cts.Cancel()
    $cts.Dispose()
    if ($null -ne $serialDev) { $serialDev.Dispose() }
    Write-Host "Порт закрыт. Выход."
}
