# Starts the local Firestore emulator with the repo's real firestore.rules (never touches the cloud).
# Needs: JDK 25 at C:\dev\tools\jdk and firebase-tools at C:\dev\tools\fbtools (see CLAUDE.md).
$jdk = (Get-ChildItem C:\dev\tools\jdk -Directory | Select-Object -First 1).FullName
$env:JAVA_HOME = $jdk; $env:Path = "$jdk\bin;$env:Path"; $env:FIREBASE_TOOLS_DISABLE_UPDATE_CHECK = 'true'
Set-Location $PSScriptRoot
Copy-Item ..\..\..\firestore.rules .\firestore.rules -Force
& C:\dev\tools\fbtools\node_modules\.bin\firebase.cmd emulators:start --only firestore --project demo-diwan-test
