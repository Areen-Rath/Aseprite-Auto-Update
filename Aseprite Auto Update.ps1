Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic

$MethodDefinition = @'
    [DllImport("shcore.dll")]
    public static extern int SetProcessDpiAwareness(int value);
'@

Add-Type -MemberDefinition $MethodDefinition -Name 'DpiUtil' -Namespace 'Win32' -PassThru | Out-Null
[Win32.DpiUtil]::SetProcessDpiAwareness(2) | Out-Null

$AnchorForm = New-Object System.Windows.Forms.Form
$AnchorForm.TopMost = $true
$AnchorForm.Text = "Aseprite+"
$AnchorForm.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
$AnchorForm.StartPosition = 'CenterScreen'
$AnchorForm.WindowState = 'Minimized'
$AnchorForm.Show()

$ParentHandle = New-Object System.Windows.Forms.NativeWindow
$ParentHandle.AssignHandle($AnchorForm.Handle)

function Open-Aseprite {
    try {
        Start-Process -FilePath "C:\aseprite\build\bin\aseprite.exe"
    } catch {
        [Microsoft.VisualBasic.Interaction]::MsgBox(
            "Failed to open Aseprite. Please ensure that Aseprite is properly installed and that the path to Aseprite is correct.",
            "OKOnly,Critical",
            "Failed to Open Aseprite"
        ) | Out-Null
    }
}

<#
    CMake, Ninja, Git and GitHub CLI must be installed and added
    to the system PATH for this script to execute further.
#>
$errorText = ""

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    $errorText += "Git is not installed or not in the system PATH.`n"
}

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    $errorText += "GitHub CLI is not installed or not in the system PATH.`n"
}

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (Test-Path $vswhere) {
    $VSPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $VSPath) {
        $errorText += "Visual Studio with C++ build tools is not installed. Please install it and try again.`n"
    }
    $VSPath = Join-Path $VSPath "Common7\Tools\Launch-VsDevShell.ps1"
} else {
    $errorText += "Visual Studio is not installed. Please install it and try again.`n"
}

if (-not (Get-Command cmake -ErrorAction SilentlyContinue)) {
    $errorText += "CMake is not installed or not in the system PATH.`n"
}

if (-not (Get-Command ninja -ErrorAction SilentlyContinue)) {
    $errorText += "Ninja is not installed or not in the system PATH.`n"
}

if (-not (Test-Path "C:\deps\skia\out\Release-x64\skia.lib")) {
    $errorText += "Skia library is not found.`n"
}

if ($errorText) {
    [Microsoft.VisualBasic.Interaction]::MsgBox(
        "$errorText`nPlease install the missing dependencies to check for updates.`nOpening Aseprite without checking for updates.",
        "OKOnly,Critical",
        "Missing Dependencies"
    ) | Out-Null
    Open-Aseprite
    $AnchorForm.Dispose()
    exit
}

$env:GIT_REDIRECT_STDERR = '2>&1'

Set-Location "C:\aseprite"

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
    Write-Output "Updating Aseprite..."
    Write-Output "`nPulling latest changes from GitHub..."
    git reset --hard origin/main
    git checkout main
    git pull
    if ($LASTEXITCODE -ne 0) {
        Write-Output "Something went wrong while pulling the latest changes from GitHub. Please check the output above for more information.`nRolling back to previous version..."
        git checkout "$current"
        pause
        exit
    }

    Write-Output "`nUpdating submodules..."
    git submodule update --init --recursive
    if ($LASTEXITCODE -ne 0) {
        Write-Output "Something went wrong while pulling the latest changes from GitHub. Please check the output above for more information.`nRolling back to previous version..."
        git checkout "$current"
        pause
        exit
    }

    Write-Output "`nOpening Visual Studio Developer Command Prompt..."
    & "$VSPath" -Arch amd64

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
        Write-Output "Something went wrong while building Aseprite. Please check the output above for more information.`nRolling back to previous version..."
        git checkout "$current"
        pause
        exit
    }
}

$encodedCommand = [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($updateScript.ToString()))

Start-Process powershell -ArgumentList "-EncodedCommand", $encodedCommand -Wait

Start-Process -FilePath "C:\aseprite\build\bin\aseprite.exe"

exit