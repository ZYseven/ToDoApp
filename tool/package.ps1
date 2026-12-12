$ErrorActionPreference='Stop'
if(!(Test-Path local/sign.pfx)){throw 'Provide local/sign.pfx and local/msixpass before packaging'}
$kit='C:\Program Files (x86)\Windows Kits\10\bin\10.0.22621.0\x64'
$dir='dist/Astra-Windows'
New-Item -Force -ItemType Directory $dir | Out-Null
Copy-Item build/windows/x64/runner/Release/* -Destination $dir -Recurse -Force
Copy-Item 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Redist\MSVC\14.42.34433\x64\Microsoft.VC143.CRT\*.dll' -Destination $dir -Force
Copy-Item build/app/outputs/flutter-apk/app-release.apk dist/Astra-Android-arm64.apk -Force
Compress-Archive -Path $dir -DestinationPath dist/Astra-Windows-x64.zip -Force
New-Item -Force -ItemType Directory local/msix/Assets | Out-Null
Copy-Item "$dir/*" -Destination local/msix -Recurse -Force
Copy-Item windows/AppxManifest.xml local/msix/ -Force
foreach($size in @{Large=150;Small=44;Store=50}.GetEnumerator()){
 $n=$size.Value
 ffmpeg -loglevel error -y -i android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png -vf "scale=$n`:$n" "local/msix/Assets/$($size.Key).png"
}
& "$kit\makeappx.exe" pack /d local/msix /p dist/Astra-Windows-x64.msix /o *> local/msix.log
if($LASTEXITCODE){Get-Content local/msix.log -Tail 6;throw 'MSIX'}
& "$kit\signtool.exe" sign /f local/sign.pfx /p (Get-Content local/msixpass) /fd SHA256 dist/Astra-Windows-x64.msix
if($LASTEXITCODE){throw 'sign'}
Get-ChildItem dist -File | Format-Table Name,Length

