unit uMain;

{
  FastGithub Delphi 版主窗体
  对应原项目 FastGithub.UI（WPF）+ FastGithub（控制台/服务）的入口与状态展示
}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.Dialogs,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.ComCtrls,
  Vcl.Menus,
  Vcl.AppEvnts,
  uTypes,
  uConfig,
  uDns,
  uResolver,
  uHosts,
  uProxy,
  uSystem;

type
  TfrmMain = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblStatus: TLabel;
    lblProxy: TLabel;
    btnStart: TButton;
    btnStop: TButton;
    btnTest: TButton;
    btnHosts: TButton;
    btnRestore: TButton;
    btnSysProxy: TButton;
    btnConfig: TButton;
    lvDomains: TListView;
    memLog: TMemo;
    StatusBar: TStatusBar;
    TrayIcon: TTrayIcon;
    PopupMenu: TPopupMenu;
    miShow: TMenuItem;
    miExit: TMenuItem;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure btnStartClick(Sender: TObject);
    procedure btnStopClick(Sender: TObject);
    procedure btnTestClick(Sender: TObject);
    procedure btnHostsClick(Sender: TObject);
    procedure btnRestoreClick(Sender: TObject);
    procedure btnSysProxyClick(Sender: TObject);
    procedure btnConfigClick(Sender: TObject);
    procedure miShowClick(Sender: TObject);
    procedure miExitClick(Sender: TObject);
    procedure TrayIconDblClick(Sender: TObject);
  private
    FConfig: TFastGithubConfig;
    FResolver: TResolver;
    FProxy: TFastGithubProxy;
    FResolved: TStringList;
    FBusy: Boolean;
    FClosing: Boolean;
    procedure LogCore(const AMessage: string);
    procedure Log(const AMessage: string);
    procedure FillDomains;
    function FindRow(const ADomain: string): TListItem;
    procedure UpdateRow(const ADomain: string; const AList: TResolvedIPs);
    procedure UpdateUi;
    procedure ResolveOne(const ADomain: string);
    procedure RunSpeedTest;
    procedure SpeedTestFinished;
  public
    property Config: TFastGithubConfig read FConfig;
  end;

var
  frmMain: TfrmMain;

implementation

{$R *.dfm}

function YesNo(AValue: Boolean; const ATrue, AFalse: string): string;
begin
  if AValue then
    Result := ATrue
  else
    Result := AFalse;
end;

{ ---------------- 日志 ---------------- }

procedure TfrmMain.LogCore(const AMessage: string);
begin
  memLog.Lines.Add(FormatDateTime('hh:nn:ss', Now) + '  ' + AMessage);
  if memLog.Lines.Count > 3000 then
    memLog.Lines.Delete(0);
end;

procedure TfrmMain.Log(const AMessage: string);
begin
  if GetCurrentThreadId <> MainThreadID then
    TThread.Queue(nil,
      procedure
      begin
        LogCore(AMessage);
      end)
  else
    LogCore(AMessage);
end;

{ ---------------- 列表 ---------------- }

procedure TfrmMain.FillDomains;
var
  i: Integer;
  Item: TListItem;
  Domains: TArray<string>;
begin
  lvDomains.Items.BeginUpdate;
  try
    lvDomains.Items.Clear;
    Domains := FConfig.HostsDomains;
    for i := 0 to High(Domains) do
    begin
      Item := lvDomains.Items.Add;
      Item.Caption := Domains[i];
      Item.SubItems.Add('');
      Item.SubItems.Add('');
      Item.SubItems.Add('');
    end;
  finally
    lvDomains.Items.EndUpdate;
  end;
end;

function TfrmMain.FindRow(const ADomain: string): TListItem;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to lvDomains.Items.Count - 1 do
    if SameText(lvDomains.Items[i].Caption, ADomain) then
      Exit(lvDomains.Items[i]);
end;

procedure TfrmMain.UpdateRow(const ADomain: string; const AList: TResolvedIPs);
var
  Item: TListItem;
  i: Integer;
  AllIPs, Best: string;
  Ms: Integer;
begin
  Item := FindRow(ADomain);
  if Item = nil then
    Exit;

  Best := '';
  Ms := LATENCY_UNREACHABLE;
  AllIPs := '';
  if Length(AList) > 0 then
  begin
    Best := AList[0].IP;
    Ms := AList[0].LatencyMs;
    for i := 0 to High(AList) do
    begin
      if i > 0 then
        AllIPs := AllIPs + ', ';
      AllIPs := AllIPs + Format('%s(%dms)', [AList[i].IP, AList[i].LatencyMs]);
    end;
  end;

  Item.SubItems[0] := Best;
  Item.SubItems[1] := IntToStr(Ms);
  Item.SubItems[2] := AllIPs;

  if Best <> '' then
    FResolved.Values[ADomain] := Best
  else
    FResolved.Values[ADomain] := '';
end;

{ ---------------- 生命周期 ---------------- }

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  FConfig := TFastGithubConfig.Create;
  FConfig.Load;
  FResolver := TResolver.Create(FConfig, Log);
  FProxy := TFastGithubProxy.Create(FConfig, FResolver, Log);
  FResolved := TStringList.Create;

  TrayIcon.Icon.Assign(Application.Icon);
  TrayIcon.Hint := 'FastGithub Delphi - GitHub 加速';
  TrayIcon.Visible := True;

  Log('FastGithub Delphi 启动');
  Log('配置文件：' + FConfig.FileName);
  Log('DNS 服务器：' + string.Join(', ', FConfig.DnsServers));
  Log(Format('代理端口：127.0.0.1:%d', [FConfig.HttpProxyPort]));
  if not IsElevated then
    Log('提示：非管理员权限，写入 hosts 可能失败，请右键"以管理员身份运行"');

  FillDomains;
  UpdateUi;
  btnTestClick(nil); // 启动后自动测速一次
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  FProxy.Free;
  FResolver.Free;
  FResolved.Free;
  FConfig.Free;
end;

procedure TfrmMain.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  if FClosing then
    Exit;
  CanClose := False;
  Hide;
  TrayIcon.BalloonTitle := 'FastGithub Delphi';
  TrayIcon.BalloonHint := '程序已最小化到托盘，代理仍在后台运行';
  TrayIcon.BalloonFlags := bfInfo;
  TrayIcon.ShowBalloonHint;
end;

procedure TfrmMain.TrayIconDblClick(Sender: TObject);
begin
  Show;
  WindowState := wsNormal;
  SetForegroundWindow(Handle);
end;

procedure TfrmMain.miShowClick(Sender: TObject);
begin
  TrayIconDblClick(nil);
end;

procedure TfrmMain.miExitClick(Sender: TObject);
begin
  FClosing := True;
  FProxy.Stop;
  if FConfig.SetSystemProxy then
    SetSystemProxy(False, '');
  TrayIcon.Visible := False;
  Close;
end;

{ ---------------- 界面状态 ---------------- }

procedure TfrmMain.UpdateUi;
var
  Running: Boolean;
  ProxyOn: Boolean;
begin
  Running := FProxy.Active;
  ProxyOn := GetSystemProxyEnabled and
    (Pos(IntToStr(FConfig.HttpProxyPort), GetSystemProxyServer) > 0);

  btnStart.Enabled := not Running;
  btnStop.Enabled := Running;

  if Running then
  begin
    lblStatus.Caption := '状态：运行中';
    lblStatus.Font.Color := clGreen;
    lblProxy.Caption := Format('本地代理：http://127.0.0.1:%d   系统代理：%s',
      [FConfig.HttpProxyPort, YesNo(ProxyOn, '已开启', '未开启')]);
  end
  else
  begin
    lblStatus.Caption := '状态：未启动';
    lblStatus.Font.Color := clGray;
    lblProxy.Caption := Format('本地代理：http://127.0.0.1:%d（未启动）', [FConfig.HttpProxyPort]);
  end;

  StatusBar.Panels[0].Text := Format('转发请求：%d', [FProxy.ForwardCount]);
  StatusBar.Panels[1].Text := Format('hosts：%s', [YesNo(HasHostsBackup, '已修改', '原始')]);
end;

{ ---------------- 功能按钮 ---------------- }

procedure TfrmMain.btnStartClick(Sender: TObject);
var
  Err: string;
begin
  if not FProxy.Start(FConfig.HttpProxyPort, Err) then
  begin
    Log('启动代理失败：' + Err);
    ShowMessage('启动代理失败：' + Err + sLineBreak + '端口可能被占用，请在配置文件中修改 HttpProxyPort');
    Exit;
  end;

  if FConfig.SetSystemProxy then
  begin
    if SetSystemProxy(True, Format('127.0.0.1:%d', [FConfig.HttpProxyPort])) then
      Log('已设置系统代理为 127.0.0.1:' + IntToStr(FConfig.HttpProxyPort))
    else
      Log('设置系统代理失败，请手动设置');
  end;

  UpdateUi;
end;

procedure TfrmMain.btnStopClick(Sender: TObject);
begin
  FProxy.Stop;
  if FConfig.SetSystemProxy then
    SetSystemProxy(False, '');
  Log('已停止加速，系统代理已关闭');
  UpdateUi;
end;

procedure TfrmMain.ResolveOne(const ADomain: string);
var
  List: TResolvedIPs;
  Proc: TThreadProcedure;
begin
  List := FResolver.ResolveSorted(ADomain, 443);
  Proc :=
    procedure
    begin
      UpdateRow(ADomain, List);
      UpdateUi;
    end;
  TThread.Queue(nil, Proc);
end;

procedure TfrmMain.btnTestClick(Sender: TObject);
begin
  if FBusy then
    Exit;
  FBusy := True;
  btnTest.Enabled := False;
  btnHosts.Enabled := False;
  lblStatus.Caption := '状态：测速中...';
  Log('开始解析并测速（' + IntToStr(Length(FConfig.HostsDomains)) + ' 个域名）');
  TThread.CreateAnonymousThread(RunSpeedTest).Start;
end;

procedure TfrmMain.RunSpeedTest;
var
  Domains: TArray<string>;
  i: Integer;
begin
  Domains := FConfig.HostsDomains;
  for i := 0 to High(Domains) do
    ResolveOne(Domains[i]);
  TThread.Queue(nil, SpeedTestFinished);
end;

procedure TfrmMain.SpeedTestFinished;
begin
  FBusy := False;
  btnTest.Enabled := True;
  btnHosts.Enabled := True;
  Log('测速完成，点击"写入 Hosts"或"开始加速"生效');
  UpdateUi;
end;

procedure TfrmMain.btnHostsClick(Sender: TObject);
var
  Entries: THostsEntries;
  i, Count: Integer;
  Err, IP: string;
begin
  SetLength(Entries, Length(FConfig.HostsDomains));
  Count := 0;
  for i := 0 to High(FConfig.HostsDomains) do
  begin
    IP := FResolved.Values[FConfig.HostsDomains[i]];
    if IP <> '' then
    begin
      Entries[Count].Domain := FConfig.HostsDomains[i];
      Entries[Count].IP := IP;
      Inc(Count);
    end;
  end;

  if Count = 0 then
  begin
    ShowMessage('还没有可用的解析结果，请先点击"重新测速"');
    Exit;
  end;

  SetLength(Entries, Count);
  if ApplyHosts(Entries, Err) then
  begin
    Log(Format('已写入 hosts，共 %d 条记录（原文件已备份）', [Count]));
    UpdateUi;
  end
  else
    Log('写入 hosts 失败：' + Err);
end;

procedure TfrmMain.btnRestoreClick(Sender: TObject);
var
  Err: string;
begin
  if RestoreHosts(Err) then
  begin
    Log('hosts 已恢复为原始内容');
    UpdateUi;
  end
  else
    Log('恢复 hosts 失败：' + Err);
end;

procedure TfrmMain.btnSysProxyClick(Sender: TObject);
var
  Port: Integer;
begin
  Port := FConfig.HttpProxyPort;
  if GetSystemProxyEnabled and (Pos(IntToStr(Port), GetSystemProxyServer) > 0) then
  begin
    SetSystemProxy(False, '');
    Log('已关闭系统代理');
  end
  else
  begin
    if not FProxy.Active then
      Log('提示：代理服务尚未启动，系统代理开启后请点击"开始加速"');
    SetSystemProxy(True, Format('127.0.0.1:%d', [Port]));
    Log('已开启系统代理 127.0.0.1:' + IntToStr(Port));
  end;
  UpdateUi;
end;

procedure TfrmMain.btnConfigClick(Sender: TObject);
begin
  if not FileExists(FConfig.FileName) then
    FConfig.Save;
  OpenUrl(FConfig.FileName);
end;

end.
