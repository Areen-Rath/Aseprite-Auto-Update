Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic

$MethodDefinition = @'
    [DllImport("shcore.dll")]
    public static extern int SetProcessDpiAwareness(int value);
'@

Add-Type -MemberDefinition $MethodDefinition -Name 'DpiUtil' -Namespace 'Win32' -PassThru | Out-Null
[Win32.DpiUtil]::SetProcessDpiAwareness(2) | Out-Null

<#
    CMake, Ninja, Git and GitHub CLI must be installed and added
    to the system PATH for this script to work properly.
#>

$asepritePath = "C:\aseprite"

$env:GIT_REDIRECT_STDERR = '2>&1'

Set-Location $asepritePath

function Open-Aseprite {
    try {
        Start-Process -FilePath "$asepritePath\build\bin\aseprite.exe"
    } catch {
        [Microsoft.VisualBasic.Interaction]::MsgBox(
            "Failed to open Aseprite. Please ensure that Aseprite is properly installed and that the path to Aseprite is correct.",
            "OKOnly,Critical",
            "Failed to Open Aseprite"
        ) | Out-Null
    }
}

$AnchorForm = New-Object System.Windows.Forms.Form
$AnchorForm.TopMost = $true
$AnchorForm.Text = "Aseprite+"
$AnchorForm.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
$AnchorForm.StartPosition = 'CenterScreen'
$AnchorForm.WindowState = 'Minimized'
$AnchorForm.Show()

$ParentHandle = New-Object System.Windows.Forms.NativeWindow
$ParentHandle.AssignHandle($AnchorForm.Handle)

$current = git describe --tags --abbrev=0
$latest = gh release view --json tagName --jq ".tagName"
if ($current -eq $latest) {
    Open-Aseprite
    $AnchorForm.Dispose()
    exit
}

$choice = [Microsoft.VisualBasic.Interaction]::MsgBox(
    "A newer version of Aseprite is available. Update?`nNOTE: This will close any instance of Aseprite.",
    "YesNo,Question",
    "Update Aseprite?"
)
if ($choice -eq "No") {
    Open-Aseprite
    $AnchorForm.Dispose()
    exit
}

Get-Process -Name "aseprite" -ErrorAction SilentlyContinue | Stop-Process -Force

$AnchorForm.Dispose()

$updateScript = {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $VSPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
        if (-not $VSPath) {
            Write-Output "Visual Studio with C++ build tools is not installed. Please install it and try again."
            pause
            exit
        }
        $VSPath = Join-Path $VSPath "Common7\Tools\VsDevCmd.bat"
    } else {
        Write-Output "Visual Studio is not installed. Please install it and try again."
        pause
        exit
    }

    Write-Output "Updating Aseprite..."
    Write-Output "`nPulling latest changes from GitHub..."
    git reset --hard origin/main
    git checkout main
    git pull
    if ($LASTEXITCODE -ne 0) {
        Write-Output "Something went wrong while pulling the latest changes from GitHub. Please check the output above for more information."
        pause
        exit
    }

    Write-Output "`nUpdating submodules..."
    git submodule update --init --recursive
    if ($LASTEXITCODE -ne 0) {
        Write-Output "Something went wrong while pulling the latest changes from GitHub. Please check the output above for more information."
        pause
        exit
    }

    Write-Output "`nOpening Visual Studio Developer Command Prompt..."
    & $VSPath -Arch amd64 -HostArch amd64
    if ($LASTEXITCODE -ne 0) {
        Write-Output "Something went wrong while opening Visual Studio Developer Command Prompt. Please check the output above for more information."
        pause
        exit
    }

    $current = git describe --tags --abbrev=0
    $version = $current + "-dev"
    Write-Output "Changing version in CMakeLists.txt to $version..."
    $lines = Get-Content -Path "src\ver\CMakeLists.txt"
    $lines[4] = "set(VERSION `"$version`")"
    $lines | Set-Content -Path "src\ver\CMakeLists.txt"

    Write-Output "Committing versioning changes..."
    git add .
    git commit -m "Aseprite+ $version"
    git tag -f -a "$current" -m "Aseprite+ $version"

    Set-Location "build"

    Write-Output "`nBuilding Aseprite with Ninja..."
    ninja aseprite
    if ($LASTEXITCODE -ne 0) {
        Write-Output "Something went wrong while building Aseprite. Please check the output above for more information."
        pause
        exit
    }
}

$encodedCommand = [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($updateScript.ToString()))

Start-Process powershell -ArgumentList "-EncodedCommand", $encodedCommand -Wait

Start-Process -FilePath "build\bin\aseprite.exe"