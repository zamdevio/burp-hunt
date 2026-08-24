' Launch burpsuite.bat with a hidden console window.
Option Explicit
Dim sh, fso, dir, bat
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
bat = dir & "\burpsuite.bat"
If fso.FileExists(bat) Then
  sh.Run """" & bat & """", 0, False
Else
  MsgBox "Missing burpsuite.bat in " & dir, 16, "Burp Suite"
End If
