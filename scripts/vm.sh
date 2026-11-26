#!/bin/bash
# Drive the Parallels Windows VM user session (no Mac mouse/keyboard involved). Used to study real Microsoft Access.
#   vm.sh cap <name>            capture VM screen -> $REF/<name>.png (REF defaults to scratchpad)
#   vm.sh click X Y             left click (VM logical coords)    vm.sh rclick X Y   vm.sh dclick X Y
#   vm.sh drag X1 Y1 X2 Y2      vm.sh keys '<SendKeys string>'    vm.sh type 'text'   vm.sh front
VM="${VM_NAME:-Windows 11}"
REF="${REF:-/tmp/accessref}"; mkdir -p "$REF"
ps() { local s; s=$(printf '%s' "$1" | iconv -t UTF-16LE | base64 | tr -d '\n'); prlctl exec "$VM" --current-user powershell -NoProfile -NonInteractive -EncodedCommand "$s"; }
PRE='Add-Type -AssemblyName System.Windows.Forms; Add-Type @"
using System; using System.Runtime.InteropServices;
public class W { [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y); [DllImport("user32.dll")] public static extern void mouse_event(int f,int dx,int dy,int d,int e); [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,int fl,int ex);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h,int c); }
"@;
$h=(Get-Process msaccess | Where-Object { $_.MainWindowTitle -like "Access - *" } | Select-Object -First 1).MainWindowHandle;
if ($h) { [W]::keybd_event(0x12,0,0,0); [W]::keybd_event(0x12,0,2,0); [W]::ShowWindow($h,5) | Out-Null; [W]::SetForegroundWindow($h) | Out-Null; Start-Sleep -Milliseconds 250 };'
mv() { echo "[W]::mouse_event(0x8001,[int]($1*65535/1488),[int]($2*65535/898),0,0); Start-Sleep -Milliseconds 160;"; }
click() { ps "$PRE $(mv $1 $2) [W]::mouse_event($3,0,0,0,0); Start-Sleep -Milliseconds 120; [W]::mouse_event($4,0,0,0,0)"; }
case "$1" in
  cap) prlctl capture "$VM" --file "$REF/$2.png" >/dev/null && echo "$REF/$2.png";;
  click) click $2 $3 2 4;;
  rclick) click $2 $3 8 16;;
  dclick) ps "$PRE $(mv $2 $3) foreach(\$i in 1..2){[W]::mouse_event(2,0,0,0,0);Start-Sleep -Milliseconds 50;[W]::mouse_event(4,0,0,0,0);Start-Sleep -Milliseconds 90}";;
  raw) ps "$PRE $2";;
  hover) ps "$PRE $(mv $2 $3)";;
  drag) ps "$PRE $(mv $2 $3) [W]::mouse_event(2,0,0,0,0); Start-Sleep -Milliseconds 200; $(mv $4 $5) Start-Sleep -Milliseconds 200; [W]::mouse_event(4,0,0,0,0)";;
  keys) ps "$PRE [System.Windows.Forms.SendKeys]::SendWait('$2')";;
  type) esc=$(printf '%s' "$2" | sed 's/[{}+^%~()]/{&}/g'); ps "$PRE [System.Windows.Forms.SendKeys]::SendWait('$esc')";;
  vk) # vk.sh vk ctrl+0x53   (modifiers ctrl/shift/alt + a hex virtual-key code, or enter/esc/tab/down/up/left/right/f1..f12 names)
     spec="$2"; code=""; mods=""
     IFS='+' read -ra parts <<< "$spec"
     for p in "${parts[@]}"; do case "$p" in ctrl) mods="$mods 0x11";; shift) mods="$mods 0x10";; alt) mods="$mods 0x12";; enter) code=0x0D;; esc) code=0x1B;; tab) code=0x09;; down) code=0x28;; up) code=0x26;; left) code=0x25;; right) code=0x27;; space) code=0x20;; delete) code=0x2E;; f[0-9]|f1[0-2]) code=$(printf '0x%X' $((0x6F + ${p#f})));; [a-z]) code=$(printf '0x%X' "'${p^^}");; *) code=$p;; esac; done
     d=""; u=""; for m in $mods; do d="$d [W]::keybd_event($m,0,0,0);"; u=" [W]::keybd_event($m,0,2,0);$u"; done
     ps "$PRE $d [W]::keybd_event($code,0,0,0); Start-Sleep -Milliseconds 40; [W]::keybd_event($code,0,2,0); $u";;
  front) ps "(New-Object -ComObject WScript.Shell).AppActivate('${2:-Sales}') | Out-Null";;
  *) echo "unknown"; exit 2;;
esac
