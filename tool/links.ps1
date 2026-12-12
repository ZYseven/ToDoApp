$plugins=(Get-Content .flutter-plugins-dependencies -Raw | ConvertFrom-Json).plugins.windows
foreach($p in $plugins){
 $link="windows/flutter/ephemeral/.plugin_symlinks/"+$p.name
 if(!(Test-Path $link)){New-Item -ItemType Junction -Path $link -Target ($p.path.Replace('\\','\')) | Out-Null}
}
