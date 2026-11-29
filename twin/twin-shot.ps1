# 在子会话内抓整屏（给图像识别用）。输出路径可用环境变量 TWIN_SHOT_OUT 或参数覆盖。
param([string]$Out = '')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$b = [System.Windows.Forms.SystemInformation]::VirtualScreen
$bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
if (-not $Out) { $Out = $env:TWIN_SHOT_OUT }
if (-not $Out) { $Out = Join-Path $PSScriptRoot 'twin-session3-shot.png' }
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
"SESSION=$((Get-Process -Id $PID).SessionId) SIZE=$($b.Width)x$($b.Height) PATH=$Out"
