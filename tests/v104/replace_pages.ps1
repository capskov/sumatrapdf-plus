param(
  [Parameter(Mandatory=$true)][string]$Exe,
  [string]$Python='python',
  [switch]$DebugFault
)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.Encoding]::UTF8

# Use a private PID, generated PDFs, and isolated appdata for every scenario.
Add-Type @"
using System;using System.Text;using System.Runtime.InteropServices;using System.Collections.Generic;
public static class ReplacePdfUI {
 delegate bool CB(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(CB c,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h,CB c,IntPtr l);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr SendMessageTimeout(IntPtr h,uint m,IntPtr w,StringBuilder l,uint f,uint t,out IntPtr result);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr h,int id);
 public static string Cls(IntPtr h){var s=new StringBuilder(256);GetClassName(h,s,s.Capacity);return s.ToString();}
 public static string Title(IntPtr h){var s=new StringBuilder(1024);GetWindowText(h,s,s.Capacity);return s.ToString();}
 public static string Read(IntPtr h){IntPtr r;var b=new StringBuilder(512);if(SendMessageTimeout(h,13,new IntPtr(b.Capacity),b,2,4000,out r)==IntPtr.Zero)throw new Exception("Read timed out");return b.ToString();}
 public static IntPtr[] Windows(uint own){var r=new List<IntPtr>();EnumWindows((h,l)=>{uint p;GetWindowThreadProcessId(h,out p);if(p==own)r.Add(h);return true;},IntPtr.Zero);return r.ToArray();}
 public static IntPtr[] Kids(IntPtr win){var r=new List<IntPtr>();EnumChildWindows(win,(h,l)=>{r.Add(h);return true;},IntPtr.Zero);return r.ToArray();}
 public static void Input(IntPtr h,string s){IntPtr r;if(SendMessageTimeout(h,12,IntPtr.Zero,new StringBuilder(s),2,4000,out r)==IntPtr.Zero)throw new Exception("Input timed out");}
 public static void Cmd(IntPtr h,int c){if(!PostMessage(h,0x111,new IntPtr(c),IntPtr.Zero))throw new Exception("Post command failed");}
 public static void Click(IntPtr h){if(!PostMessage(h,0xF5,IntPtr.Zero,IntPtr.Zero))throw new Exception("Click failed");}
}
"@
function Wait-Ui([scriptblock]$Probe,[string]$Label,[int]$Seconds=22) {
  $end=(Get-Date).AddSeconds($Seconds)
  do {
    $x=& $Probe
    if($x){return $x}
    Start-Sleep -Milliseconds 180
  } while((Get-Date) -lt $end)
  $titles=@([ReplacePdfUI]::Windows($proc.Id) | ForEach-Object {"$([ReplacePdfUI]::Cls($_))/$([ReplacePdfUI]::Title($_))"}) -join '; '
  throw "Timed out: $Label ($titles), log at $log"
}
function Wait-Edit([int]$Action,[bool]$Ok=$true) {
  $needle="PageEditFinished: action=$Action ok=$([int]$Ok)"
  Wait-Ui {if(Test-Path -LiteralPath $log){Select-String -LiteralPath $log -SimpleMatch $needle -Quiet}} $needle | Out-Null
}

$t=Join-Path $env:TEMP ('sumatra-unequal-replace-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $t | Out-Null
@"
import pathlib, sys
import pymupdf as f
base=pathlib.Path(sys.argv[1])
for tag,n in (("A",6),("B",12)):
    with f.open() as d:
        for i in range(n):
            p=d.new_page(width=595,height=842)
            p.insert_text((72,100),f"{tag}-{i+1:02d}")
        d.set_page_labels([{"startpage":0,"style":"D","prefix":tag+"-label-","firstpagenum":21}])
        if tag=="A":
            d.set_toc([[1,"paired target",2],[1,"unselected tail",6]])
            d[0].insert_link({"kind":f.LINK_GOTO,"from":f.Rect(70,140,100,170),"page":1,"to":f.Point(0,0)})
            d[0].insert_link({"kind":f.LINK_GOTO,"from":f.Rect(70,180,100,210),"page":5,"to":f.Point(0,0)})
            d[1].add_text_annot((90,200),"keep original")
            d[4].add_text_annot((90,250),"removed in shrink")
        if tag=="B":
            d[4].add_text_annot((90,200),"newly inserted annotation")
        d.save(base/(tag+".pdf"))
"@ | & $Python -X utf8 - $t
if($LASTEXITCODE){throw 'Fixture generation failed (requires pymupdf)'}

$cases=@('shrink','grow','undo','redo','cancel')
if($DebugFault){$cases+= 'fault'}
foreach($case in $cases){
  $run=Join-Path $t $case
  $ad=Join-Path $run 'appdata'
  New-Item -ItemType Directory -Path $ad -Force | Out-Null
  Set-Content -LiteralPath (Join-Path $ad 'SumatraPDF-settings.txt') -Value @('CheckForUpdates = false','UiLanguage = en') -Encoding utf8
  $doc=Join-Path $run 'input.pdf'
  Copy-Item -LiteralPath (Join-Path $t 'A.pdf') -Destination $doc
  $sha=(Get-FileHash -LiteralPath $doc).Hash
  $src=Join-Path $t 'B.pdf'
  $srcHash=(Get-FileHash -LiteralPath $src).Hash
  $log=Join-Path $run 'app.log'
  $old=$env:SUMATRA_TEST_PAGEEDIT_FAIL
  if($case -eq 'fault'){$env:SUMATRA_TEST_PAGEEDIT_FAIL='replace_after_first_insert'}
  try {
    $proc=Start-Process -FilePath $Exe -ArgumentList ('-appdata "{0}" -log-to-file "{1}" -new-window "{2}"' -f $ad,$log,$doc) -WindowStyle Hidden -PassThru
  } finally {
    $env:SUMATRA_TEST_PAGEEDIT_FAIL=$old
  }
  try {
    $main=Wait-Ui { [ReplacePdfUI]::Windows($proc.Id) | Where-Object {[ReplacePdfUI]::Cls($_) -eq 'SUMATRA_PDF_FRAME' -and [ReplacePdfUI]::Title($_) -like '*input.pdf*'} | Select-Object -First 1 } 'open PDF'
    [ReplacePdfUI]::Cmd($main,509)
    $dlg=Wait-Ui { [ReplacePdfUI]::Windows($proc.Id)|Where-Object {[ReplacePdfUI]::Cls($_) -eq 'SUMATRA_PAGES_FROM_FILE'}|Select-Object -First 1 } 'replace dialog'
    $ed=Wait-Ui {
      $edits=@([ReplacePdfUI]::Kids($dlg)|Where-Object {[ReplacePdfUI]::Cls($_) -eq 'Edit'})
      if($edits.Count -eq 3){$edits}
    } 'range fields'
    $ok=[ReplacePdfUI]::Kids($dlg)|Where-Object {[ReplacePdfUI]::Cls($_) -eq 'Button' -and [ReplacePdfUI]::Read($_) -eq '确定'}|Select-Object -First 1
    if(!$ok){throw 'Replacement confirm button not found'}
    if([ReplacePdfUI]::IsWindowEnabled($ok)){throw 'Confirm enabled before source file picked'}
    [ReplacePdfUI]::Input($ed[0],'2,4-5')
    [ReplacePdfUI]::Input($ed[1],$src)
    [ReplacePdfUI]::Input($ed[2],'2,4')
    $preview=[ReplacePdfUI]::GetDlgItem($dlg,1004)
    $summary=[ReplacePdfUI]::Read($preview)
    if($summary -notmatch '选中 3 页，替换为 2 页；文档总页数：6 → 5 页'){throw "Wrong shrink preview: $summary"}
    if($case -ne 'shrink'){
      [ReplacePdfUI]::Input($ed[2],'2-11')
      $summary=[ReplacePdfUI]::Read($preview)
      if($summary -notmatch '选中 3 页，替换为 10 页；文档总页数：6 → 13 页'){throw "Wrong growth preview: $summary"}
    }
    if(![ReplacePdfUI]::IsWindowEnabled($ok)){throw 'Confirm disabled after valid ranges'}
    if($case -eq 'cancel'){
      [ReplacePdfUI]::PostMessage($dlg,0x10,[IntPtr]0,[IntPtr]0)|Out-Null
      Wait-Ui {[ReplacePdfUI]::IsWindowEnabled($main)} 'cancel closes replace dialog'|Out-Null
    } else {
      [ReplacePdfUI]::Click($ok)
      Wait-Edit 5 ($case -ne 'fault')
      if($case -in @('undo','redo')) {
        [ReplacePdfUI]::Cmd($main,506)
        Wait-Edit 7
      }
      if($case -eq 'redo'){
        [ReplacePdfUI]::Cmd($main,507)
        Wait-Edit 8
      }
      if($case -eq 'fault'){
        if((Get-FileHash -LiteralPath $doc).Hash -ne $sha){throw 'Fault overwrote original PDF'}
        $failure=Wait-Ui { [ReplacePdfUI]::Windows($proc.Id) | Where-Object {[ReplacePdfUI]::Cls($_) -eq '#32770'} | Select-Object -First 1 } 'injected failure warning'
        [ReplacePdfUI]::PostMessage($failure,0x10,[IntPtr]0,[IntPtr]0)|Out-Null
        Wait-Ui {[ReplacePdfUI]::IsWindowEnabled($main)} 'warning closes'|Out-Null
        # Save a subsequent independent edit so PDF parsing verifies the real
        # in-memory rollback, not merely the unchanged disk copy.
        [ReplacePdfUI]::Cmd($main,511)
        Wait-Edit 3
      }
      [ReplacePdfUI]::Cmd($main,272)
      Wait-Ui {try{(Get-FileHash -LiteralPath $doc).Hash -ne $sha}catch{}} 'save edited PDF' | Out-Null
    }
    if($case -eq 'cancel' -and (Get-FileHash -LiteralPath $doc).Hash -ne $sha){throw 'Cancel modified original PDF'}
    if((Get-FileHash -LiteralPath $src).Hash -ne $srcHash){throw 'Source PDF modified'}
    @"
import sys, pymupdf as f
name,path=sys.argv[1:]
mode="old" if name in ("undo","cancel","fault") else ("shrink" if name=="shrink" else "grow")
expect={
    "old": ([f"A-{i:02d}" for i in range(1,7)], [21,22,23,24,25,26], 6),
    "shrink": (["A-01","B-02","A-03","B-04","A-06"], [21,22,23,24,26], 5),
    "grow": (["A-01","B-02","A-03","B-03","B-04"]+[f"B-{i:02d}" for i in range(5,12)]+["A-06"],
             [21,22,23,24,25]+[None]*7+[26], 13)
}[mode]
with f.open(path) as d:
    seq=[p.get_text().strip() for p in d]
    assert seq==expect[0], (seq,expect[0])
    assert sum(p.rotation!=0 for p in d)==int(name=="fault")
    for p,n in zip(d,expect[1]):
        assert p.get_label()==(f"A-label-{n}" if n else str(p.number+1)), (p.number,p.get_label(),n)
    assert [(title,p) for _,title,p in d.get_toc()]==[("paired target",2),("unselected tail",expect[2])]
    assert [link["page"] for link in d[0].get_links() if link["kind"]==f.LINK_GOTO]==[1,expect[2]-1]
    assert any(a.info["content"]=="keep original" for a in d[1].annots())
    if mode=="grow": assert any(a.info["content"]=="newly inserted annotation" for a in d[5].annots())
print("PASS",name,seq)
"@ | & $Python -X utf8 - $case $doc
    if($LASTEXITCODE){throw "Verification failed: $run"}
  } finally {
    if(!$proc.HasExited){Stop-Process -Id $proc.Id -ErrorAction SilentlyContinue}
  }
}
"Test evidence: $t"
