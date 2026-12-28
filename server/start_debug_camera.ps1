# Run in PowerShell 7 as the logged-in desktop user. No webcam network port.
param(
    [Parameter(Mandatory)][string]$DeviceId,
    [string]$CameraName = 'FHD Camera',
    [switch]$SelfTest
)
$ErrorActionPreference = 'Stop'
$ffmpeg = (Get-Command ffmpeg.exe).Source
$python = Join-Path $PSScriptRoot '.venv\Scripts\python.exe'
$pipeName = 'smart-bottle-' + [guid]::NewGuid().ToString('N')
$opts = [IO.Pipes.PipeOptions]::Asynchronous -bor [IO.Pipes.PipeOptions]::CurrentUserOnly
$pipe = [IO.Pipes.NamedPipeServerStream]::new($pipeName, [IO.Pipes.PipeDirection]::Out, 1,
    [IO.Pipes.PipeTransmissionMode]::Byte, $opts)
$start = [Diagnostics.ProcessStartInfo]::new($python)
$start.WorkingDirectory = $PSScriptRoot
$start.UseShellExecute = $false
$start.Environment['APP_ENV'] = 'development'
$start.Environment['DEBUG_CAMERA_DEVICE_ID'] = $DeviceId
$start.Environment['SB_CAMERA_PIPE'] = $pipeName
if ($SelfTest) {
    $start.ArgumentList.Add('camera_smoke.py')
} else {
    $start.ArgumentList.Add('run_local_win.py')
}
try {
    $backend = [Diagnostics.Process]::Start($start)
    Write-Host "Debug camera standby for $DeviceId. Only requested frames activate $CameraName."
    while (!$backend.HasExited) {
        $pending = $pipe.WaitForConnectionAsync()
        while (!$pending.Wait(250)) { if ($backend.HasExited) { break } }
        if ($backend.HasExited) { break }
        try {
            $info = [Diagnostics.ProcessStartInfo]::new($ffmpeg)
            $info.UseShellExecute = $false
            $info.RedirectStandardOutput = $true
            foreach ($arg in @('-nostdin','-hide_banner','-loglevel','error','-f','dshow','-i',
                "video=$CameraName",'-frames:v','1','-c:v','mjpeg','-f','image2pipe','pipe:1')) {
                $info.ArgumentList.Add($arg)
            }
            $capture = [Diagnostics.Process]::Start($info)
            try {
                $frame = [IO.MemoryStream]::new()
                $copy = $capture.StandardOutput.BaseStream.CopyToAsync($frame)
                if (!$copy.Wait(7000)) { throw 'Camera timeout' }
                $pipe.Write([BitConverter]::GetBytes([int]$frame.Length), 0, 4)
                $frame.WriteTo($pipe)
                $pipe.WaitForPipeDrain()
                $frame.Dispose()
            } finally {
                if (!$capture.HasExited -and !$capture.WaitForExit(500)) { $capture.Kill() }
                $capture.Dispose()
            }
        } catch { Write-Warning $_ } finally { $pipe.Disconnect() }
    }
    if ($backend.ExitCode -ne 0) { throw "Backend failed: $($backend.ExitCode)" }
} finally {
    $pipe.Dispose()
    if ($backend -and !$backend.HasExited) { $backend.Kill($true) }
}
