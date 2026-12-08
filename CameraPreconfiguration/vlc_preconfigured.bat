rem This script pre configures vlc so it uses webcam as capture source, it also sets 
rem image quality and desired window size.

@echo off
setlocal

rem To check current window size, type below command in cmd window:
rem powershell -NoProfile -Command "Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public class Win32 { [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left,Top,Right,Bottom; } [DllImport(\"user32.dll\")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT r); }'; $p=Get-Process vlc | ? {$_.MainWindowHandle -ne 0} | Select-Object -First 1; $r=New-Object Win32+RECT; [Win32]::GetWindowRect($p.MainWindowHandle,[ref]$r)|Out-Null; Write-Host ('X={0} Y={1} Width={2} Height={3}' -f $r.Left,$r.Top,($r.Right-$r.Left),($r.Bottom-$r.Top))"


set "X=100"
set "Y=100"
set "WIDTH=500"
set "HEIGHT=484"

start "" "C:\Program Files\VideoLAN\VLC\vlc.exe" ^
 --no-one-instance ^
 --no-qt-video-autoresize ^
 dshow:// ^
 :dshow-vdev="CNE-HWC2N" ^
 :dshow-size=1920x1080 ^
 :dshow-chroma=MJPG ^
 :dshow-fps=30 ^
 :live-caching=50

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class Win32 { [DllImport(\"user32.dll\", SetLastError=true)] public static extern bool MoveWindow(IntPtr hWnd,int X,int Y,int W,int H,bool repaint); }';" ^
 "$p=$null;" ^
 "for($i=0;$i -lt 100;$i++){" ^
 "  $p=Get-Process vlc -ErrorAction SilentlyContinue | Where-Object {$_.MainWindowHandle -ne 0} | Sort-Object StartTime -Descending | Select-Object -First 1;" ^
 "  if($p){break}; Start-Sleep -Milliseconds 100" ^
 "};" ^
 "if($p){" ^
 "  Start-Sleep -Seconds 2;" ^
 "  $p.Refresh();" ^
 "  [Win32]::MoveWindow($p.MainWindowHandle,%X%,%Y%,%WIDTH%,%HEIGHT%,$true) | Out-Null" ^
 "}"

endlocal
