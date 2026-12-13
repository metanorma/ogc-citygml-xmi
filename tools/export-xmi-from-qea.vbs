' Export one package of an Enterprise Architect project to XMI (with diagram
' images) through EA's COM automation interface. Companion of
' tools/export-xmi-from-qea.sh, which supplies every argument; the script takes
' no interactive input.
'
'   cscript //Nologo export-xmi-from-qea.vbs PROJECT.eap|.qea "Package Name" OUTPUT.xmi
'           XMIType DiagramXML DiagramImage FormatXML UseDTD
'
' The last five arguments are the positional parameters of
' ProjectInterface.ExportPackageXMI (Enterprise Architect User Guide,
' "Project Interface"):
'   XMIType      EnumXMIType: 18 = xmiEA242 (UML 2.4.1 / XMI 2.4.2)
'   DiagramXML   0 = no diagrams, 1 = export diagrams, 2 = diagrams + alternative images
'   DiagramImage -1 = none, 0 = EMF, 1 = BMP, 2 = GIF, 3 = PNG, 4 = JPG
'   FormatXML    1 = format the XML output
'   UseDTD       1 = emit a DTD declaration
'
' On success the last line printed is "EXPORT_OK <file> <bytes>"; on failure
' "ERROR: ..." is printed and the exit code is 1. The caller must look for
' EXPORT_OK: when hosted under CrossOver, an unhandled VBScript runtime error
' prints nothing at all and still exits with code 0, so every statement below
' runs under On Error Resume Next and is checked explicitly.
'
' Repository.Models.Count is never evaluated while no project is open: with
' EA 16.1 that call does not return.

Option Explicit

Dim projectPath, packageName, outFile
Dim xmiType, diagramXml, diagramImage, formatXml, useDtd
Dim fso, repo, weOpened

If WScript.Arguments.Count <> 8 Then
    WScript.Echo "ERROR: expected 8 arguments, got " & WScript.Arguments.Count
    WScript.Quit 2
End If

projectPath = WScript.Arguments(0)
packageName = WScript.Arguments(1)
outFile = WScript.Arguments(2)
xmiType = CLng(WScript.Arguments(3))
diagramXml = CLng(WScript.Arguments(4))
diagramImage = CLng(WScript.Arguments(5))
formatXml = CLng(WScript.Arguments(6))
useDtd = CLng(WScript.Arguments(7))

Set fso = CreateObject("Scripting.FileSystemObject")
Set repo = Nothing
weOpened = False

If Not fso.FileExists(projectPath) Then
    Fail "project file not found: " & projectPath
End If
' Never overwrite: a stale file could pass for a fresh export if EA failed.
If fso.FileExists(outFile) Then
    Fail "output file already exists: " & outFile
End If

Log "project:     " & projectPath
Log "package:     " & packageName
Log "output:      " & outFile
Log "options:     XMIType=" & xmiType & " DiagramXML=" & diagramXml & _
    " DiagramImage=" & diagramImage & " FormatXML=" & formatXml & " UseDTD=" & useDtd

On Error Resume Next

' ---- get an idle automation server -------------------------------------
' A previous run that died leaves its EA instance behind. When that instance
' still holds OUR project file it is released here; an instance holding any
' other project is left alone and reported.
Dim attempt, cs
For attempt = 1 To 3
    Set repo = CreateObject("EA.Repository")
    If Err.Number <> 0 Then Fail "cannot create EA.Repository: " & Err.Description
    repo.EnableUI = False   ' suppresses dialogs; ignored by EA versions without it
    Err.Clear
    cs = repo.ConnectionString & ""
    If Err.Number <> 0 Then Fail "cannot read Repository.ConnectionString: " & Err.Description
    If cs = "" Then Exit For
    If StrComp(cs, projectPath, vbTextCompare) <> 0 Then
        Set repo = Nothing
        Fail "Enterprise Architect is running with another project open (" & cs & "); close it first"
    End If
    Log "releasing a leftover EA instance that still holds " & cs
    weOpened = True
    Release
    WScript.Sleep 2000
Next
If repo Is Nothing Then
    Fail "no idle EA.Repository could be obtained after " & (attempt - 1) & " attempts"
End If

' ---- open the project --------------------------------------------------
Dim opened
opened = repo.OpenFile(projectPath)
If Err.Number <> 0 Then Fail "Repository.OpenFile: " & Err.Description
If Not opened Then Fail "Repository.OpenFile returned False for " & projectPath
weOpened = True
cs = repo.ConnectionString & ""
If Err.Number <> 0 Then Fail "cannot read Repository.ConnectionString: " & Err.Description
Log "EA connection: " & cs

' ---- locate the package: exactly one of that name in the whole tree ----
Dim matchCount, matchGuid, matchInfo
matchCount = 0
matchInfo = ""
FindPackages repo.Models, packageName
If Err.Number <> 0 Then Fail "walking the package tree: " & Err.Description
If matchCount <> 1 Then
    Fail "expected exactly one package named """ & packageName & """, found " & _
        matchCount & " " & matchInfo
End If

Dim pi, xmlGuid
Set pi = repo.GetProjectInterface()
If Err.Number <> 0 Then Fail "Repository.GetProjectInterface: " & Err.Description
xmlGuid = pi.GUIDtoXML(matchGuid) & ""
If Err.Number <> 0 Then Fail "ProjectInterface.GUIDtoXML: " & Err.Description
Log "package GUID: " & xmlGuid & "  [" & matchInfo & "]"

' ---- export ------------------------------------------------------------
Dim result
result = pi.ExportPackageXMI(xmlGuid, xmiType, diagramXml, diagramImage, formatXml, useDtd, outFile)
If Err.Number <> 0 Then Fail "ProjectInterface.ExportPackageXMI: " & Err.Description
Log "ExportPackageXMI returned: " & result & ""

' ---- release the automation server -------------------------------------
Release

If Not fso.FileExists(outFile) Then
    Fail "EA reported no error but wrote no file: " & outFile
End If
Log "EXPORT_OK " & outFile & " " & fso.GetFile(outFile).Size
WScript.Quit 0

' ---------------------------------------------------------------- helpers
Sub Log(message)
    WScript.Echo message
End Sub

Sub Fail(message)
    Log "ERROR: " & message
    Release
    WScript.Quit 1
End Sub

Sub Release()
    On Error Resume Next
    If Not (repo Is Nothing) Then
        ' CloseFile first: Exit with a modified project open could prompt.
        If weOpened Then
            repo.CloseFile()
            Err.Clear
        End If
        repo.Exit()
        Err.Clear
    End If
    Set repo = Nothing
    weOpened = False
End Sub

' collection: a Repository.Models or Package.Packages Collection of Package objects
Sub FindPackages(collection, name)
    Dim i, pkg
    For i = 0 To collection.Count - 1
        Set pkg = collection.GetAt(i)
        If StrComp(pkg.Name & "", name, vbTextCompare) = 0 Then
            matchCount = matchCount + 1
            matchGuid = pkg.PackageGUID
            matchInfo = pkg.Name & " (Package_ID " & pkg.PackageID & ")"
        End If
        FindPackages pkg.Packages, name
    Next
End Sub
