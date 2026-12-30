'use strict'
// 윈도우의 진짜 마우스를 움직이는 점검용 도구
const { spawn } = require('node:child_process')
const { createInterface } = require('node:readline')

const script = `
Add-Type -Namespace Desk -Name Mouse -MemberDefinition '
[StructLayout(LayoutKind.Sequential)] public struct Point { public int X; public int Y; }
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(uint flags, int x, int y, uint data, UIntPtr extra);
[DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(Point point);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);'
[void][Desk.Mouse]::SetProcessDPIAware()
[Console]::Out.WriteLine('ready')
while ($line = [Console]::In.ReadLine()) {
  $name, $x, $y = $line.Split(' ')
  $answer = 'ok'
  switch ($name) {
    'move' { [void][Desk.Mouse]::SetCursorPos($x, $y) }
    'down' { [Desk.Mouse]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero) }
    'up' { [Desk.Mouse]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero) }
    'owner' {
      $point = New-Object Desk.Mouse+Point; $point.X = $x; $point.Y = $y
      $process = [uint32]0
      [void][Desk.Mouse]::GetWindowThreadProcessId([Desk.Mouse]::WindowFromPoint($point), [ref]$process)
      $answer = $process
    }
  }
  [Console]::Out.WriteLine($answer)
}`

/** @returns 한 줄 명령을 보내고 답을 받는 함수. `move x y`, `down`, `up`, `owner x y`(그 자리 창의 프로세스 번호) */
exports.openMouse = async () => {
  const shell = spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-EncodedCommand', Buffer.from(script, 'utf16le').toString('base64')], { stdio: ['pipe', 'pipe', 'ignore'], windowsHide: true })
  const lines = createInterface({ input: shell.stdout })[Symbol.asyncIterator]()
  const next = async () => {
    const { value, done } = await lines.next()
    if (done) throw new Error('마우스 도구가 끝남')
    return value
  }
  await next()
  const mouse = (...command) => { shell.stdin.write(`${command.join(' ')}\n`); return next() }
  mouse.close = () => shell.kill()
  return mouse
}
