Set-Location -LiteralPath $PSScriptRoot
$lib='C:\Windows\Microsoft.NET\Framework64\v4.0.30319'
$params = @('/nologo','/target:winexe','/platform:x64','/codepage:65001','/out:KanaOrbit.exe',"/r:$lib\WPF\UIAutomationClient.dll","/r:$lib\WPF\UIAutomationTypes.dll","/r:$lib\WPF\WindowsBase.dll","/r:$lib\Accessibility.dll")
if (Test-Path KanaOrbit.ico){$params += '/win32icon:KanaOrbit.ico'}
foreach($v in 'a','i','u','e','o'){$params += "/resource:Vowel recordings\kana-$v.wav,$v.wav"}
& "$lib\csc.exe" @params KanaOrbit.cs Kana.cs Wheel.cs Menu.cs Shortcuts.cs Glass.cs Speech.cs
if ($LASTEXITCODE -ne 0){throw 'Compile failed'}
