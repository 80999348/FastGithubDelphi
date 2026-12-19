program TestForm;

{ 窗体冒烟测试：真实运行消息循环，验证 dfm 资源、托盘图标、测速线程与界面刷新 }
{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  Vcl.Forms,
  Vcl.ExtCtrls,
  Vcl.ComCtrls,
  uMain in '..\src\uMain.pas' {frmMain},
  uTypes in '..\src\uTypes.pas',
  uConfig in '..\src\uConfig.pas',
  uDns in '..\src\uDns.pas',
  uResolver in '..\src\uResolver.pas',
  uHosts in '..\src\uHosts.pas',
  uSystem in '..\src\uSystem.pas',
  uProxy in '..\src\uProxy.pas';

type
  TInspector = class
  private
    FTimer: TTimer;
  public
    constructor Create;
    procedure OnTimer(Sender: TObject);
  end;

constructor TInspector.Create;
begin
  FTimer := TTimer.Create(nil);
  FTimer.Interval := 12000;
  FTimer.OnTimer := OnTimer;
end;

procedure TInspector.OnTimer(Sender: TObject);
var
  i: Integer;
  Item: TListItem;
begin
  FTimer.Enabled := False;
  Writeln('窗体创建成功：', frmMain.Caption);
  Writeln('代理端口：', frmMain.Config.HttpProxyPort,
    '，域名数：', frmMain.lvDomains.Items.Count);
  Writeln('--- 列表 ---');
  for i := 0 to frmMain.lvDomains.Items.Count - 1 do
  begin
    Item := frmMain.lvDomains.Items[i];
    Writeln(Format('  %-34s %-18s %s', [Item.Caption, Item.SubItems[0], Item.SubItems[1]]));
  end;
  Writeln('--- 日志 ---');
  for i := 0 to frmMain.memLog.Lines.Count - 1 do
    Writeln('  ', frmMain.memLog.Lines[i]);
  Application.Terminate;
end;

var
  Inspector: TInspector;

begin
  Application.Initialize;
  Application.CreateForm(TfrmMain, frmMain);
  Inspector := TInspector.Create;
  Application.Run;
  Writeln('done.');
  Inspector.Free;
end.
