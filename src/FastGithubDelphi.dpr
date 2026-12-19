program FastGithubDelphi;

{
  FastGithub 的 Delphi 移植版（VCL）
  编译：dcc32 FastGithubDelphi.dpr  或直接用 RAD Studio 打开本 dpr
  运行：FastGithubDelphi.exe（写入 hosts 需要管理员权限）
}

uses
  Vcl.Forms,
  uTypes in 'uTypes.pas',
  uConfig in 'uConfig.pas',
  uDns in 'uDns.pas',
  uResolver in 'uResolver.pas',
  uHosts in 'uHosts.pas',
  uSystem in 'uSystem.pas',
  uProxy in 'uProxy.pas',
  uMain in 'uMain.pas' {frmMain};

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'FastGithub Delphi';
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.
