' Launch burpsuite.bat with a hidden console window; forward script args.
Option Explicit
Dim sh, fso, dir, bat, args, i, a
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
bat = dir & "\burpsuite.bat"
args = ""
For i = 0 To WScript.Arguments.Count - 1
  a = WScript.Arguments(i)
  If InStr(a, " ") > 0 Then
    args = args & " """ & Replace(a, """", """""") & """"
  Else
    args = args & " " & a
  End If
Next
If fso.FileExists(bat) Then
  sh.Run """" & bat & """" & args, 0, False
Else
  MsgBox "Missing burpsuite.bat in " & dir, 16, "Burp Suite"
End If
