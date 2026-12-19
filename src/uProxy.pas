unit uProxy;

{
  本地 HTTP 正向代理，对应 C# 项目 FastGithub.HttpServer：
    - HttpProxyMiddleware：解析请求行，区分 CONNECT 隧道与普通 http 代理
    - TunnelMiddleware   ：把隧道连接的目标域名替换为"最快 IP"
    - HttpProxyPacMiddleware：PAC 脚本（本移植以系统代理 + 全局转发替代）
  实现基于 Indy（TIdTCPServer / TIdTCPClient），不依赖 Kestrel。
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  IdContext,
  IdCustomTCPServer,
  IdTCPServer,
  IdTCPClient,
  IdIOHandler,
  IdException,
  IdGlobal,
  uTypes,
  uConfig,
  uResolver;

type
  /// <summary>上游 → 客户端 的单向数据泵线程</summary>
  TPumpThread = class(TThread)
  private
    FSrc, FDst: TIdIOHandler;
    FDone: TEvent;
  protected
    procedure Execute; override;
  public
    constructor Create(ASrc, ADst: TIdIOHandler; ADone: TEvent);
  end;

  TFastGithubProxy = class
  private
    FServer: TIdTCPServer;
    FConfig: TFastGithubConfig;
    FResolver: TResolver;
    FLog: TLogProc;
    FActive: Boolean;
    FForwardCount: Integer;
    procedure ServerExecute(AContext: TIdContext);
    function ConnectUpstream(const AHost: string; APort: Integer;
      out AUpstream: TIdTCPClient; out ATargetDesc: string): Boolean;
    procedure Relay(AContext: TIdContext; AUpstream: TIdTCPClient);
    procedure DoLog(const AMessage: string);
  public
    constructor Create(AConfig: TFastGithubConfig; AResolver: TResolver; ALog: TLogProc);
    destructor Destroy; override;
    function Start(APort: Integer; out AError: string): Boolean;
    procedure Stop;
    property Active: Boolean read FActive;
    property ForwardCount: Integer read FForwardCount;
  end;

implementation

/// <summary>拆分 host:port，支持 [IPv6]:port</summary>
procedure SplitHostPort(const ATarget: string; out AHost: string; out APort: Integer;
  ADefaultPort: Integer);
var
  P: Integer;
  S: string;
begin
  S := ATarget;
  AHost := S;
  APort := ADefaultPort;

  P := LastDelimiter(':', S);
  if (P > 0) and (P < Length(S)) then
  begin
    if TryStrToInt(Copy(S, P + 1, MaxInt), APort) then
      AHost := Copy(S, 1, P - 1);
  end;

  AHost := AHost.Trim(['[', ']']);
end;

function LooksLikeIP(const AHost: string): Boolean;
var
  i: Integer;
  Ch: Char;
  HasDot, HasColon: Boolean;
begin
  HasDot := False;
  HasColon := False;
  for i := 1 to Length(AHost) do
  begin
    Ch := AHost[i];
    if Ch = '.' then
      HasDot := True
    else if Ch = ':' then
      HasColon := True
    else if not CharInSet(Ch, ['0'..'9', 'a'..'f', 'A'..'F']) then
      Exit(False);
  end;
  Result := (HasDot or HasColon) and (Length(AHost) > 0);
end;

{ TPumpThread }

constructor TPumpThread.Create(ASrc, ADst: TIdIOHandler; ADone: TEvent);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FSrc := ASrc;
  FDst := ADst;
  FDone := ADone;
end;

procedure TPumpThread.Execute;
var
  Buf: TIdBytes;
  N: Integer;
begin
  while (not Terminated) and (FDone.WaitFor(0) = wrTimeout) do
  begin
    try
      if FSrc.CheckForDataOnSource(100) then
      begin
        N := FSrc.InputBuffer.Size;
        if N > 0 then
        begin
          SetLength(Buf, N);
          FSrc.ReadBytes(Buf, N, False);
          FDst.Write(Buf);
        end;
      end
      else if not FSrc.Connected then
      begin
        FDone.SetEvent;
        Break;
      end;
    except
      FDone.SetEvent;
      Break;
    end;
  end;
end;

{ TFastGithubProxy }

constructor TFastGithubProxy.Create(AConfig: TFastGithubConfig; AResolver: TResolver;
  ALog: TLogProc);
begin
  inherited Create;
  FConfig := AConfig;
  FResolver := AResolver;
  FLog := ALog;
  FServer := TIdTCPServer.Create(nil);
  FServer.OnExecute := ServerExecute;
  FServer.MaxConnections := 0;
  FServer.ListenQueue := 256;
end;

destructor TFastGithubProxy.Destroy;
begin
  Stop;
  FServer.Free;
  inherited;
end;

procedure TFastGithubProxy.DoLog(const AMessage: string);
begin
  if Assigned(FLog) then
    FLog(AMessage);
end;

function TFastGithubProxy.Start(APort: Integer; out AError: string): Boolean;
begin
  Result := False;
  AError := '';
  if FActive then
    Exit(True);

  try
    FServer.Bindings.Clear;
    with FServer.Bindings.Add do
    begin
      IP := '127.0.0.1';
      Port := APort;
    end;
    FServer.DefaultPort := APort;
    FServer.Active := True;
    FActive := True;
    Result := True;
    DoLog(Format('已监听 http://127.0.0.1:%d，http/https 正向代理启动完成', [APort]));
  except
    on E: Exception do
    begin
      AError := E.Message;
      FActive := False;
    end;
  end;
end;

procedure TFastGithubProxy.Stop;
begin
  if FActive then
  begin
    FServer.Active := False;
    FActive := False;
    DoLog('代理服务已停止');
  end;
end;

function TFastGithubProxy.ConnectUpstream(const AHost: string; APort: Integer;
  out AUpstream: TIdTCPClient; out ATargetDesc: string): Boolean;
var
  IP: string;
  Ms: Integer;
begin
  Result := False;
  ATargetDesc := AHost;
  AUpstream := TIdTCPClient.Create(nil);
  AUpstream.Port := APort;
  AUpstream.ConnectTimeout := 10000;
  AUpstream.ReadTimeout := -1;

  if LooksLikeIP(AHost) then
    AUpstream.Host := AHost
  else if FConfig.IsProxyDomain(AHost) then
  begin
    IP := FResolver.ResolveFastest(AHost, APort, Ms);
    if IP <> '' then
    begin
      AUpstream.Host := IP;
      ATargetDesc := Format('%s->%s(%dms)', [AHost, IP, Ms]);
    end
    else
    begin
      AUpstream.Host := AHost;
      ATargetDesc := AHost + '(解析失败，使用系统DNS)';
    end;
  end
  else
    AUpstream.Host := AHost;

  try
    AUpstream.Connect;
    Result := True;
  except
    on E: Exception do
    begin
      DoLog(Format('连接 %s:%d 失败：%s', [AHost, APort, E.Message]));
      FreeAndNil(AUpstream);
      Result := False;
    end;
  end;
end;

procedure TFastGithubProxy.Relay(AContext: TIdContext; AUpstream: TIdTCPClient);
var
  Done: TEvent;
  Pump: TPumpThread;
  ClientIO: TIdIOHandler;
  Buf: TIdBytes;
  N: Integer;
  Closed: Boolean;
begin
  ClientIO := AContext.Connection.IOHandler;
  Done := TEvent.Create(nil, True, False, '');
  Pump := TPumpThread.Create(AUpstream.IOHandler, ClientIO, Done);
  try
    Pump.Start;
    Closed := False;
    while (not Closed) and (Done.WaitFor(0) = wrTimeout) do
    begin
      try
        if ClientIO.CheckForDataOnSource(100) then
        begin
          N := ClientIO.InputBuffer.Size;
          if N > 0 then
          begin
            SetLength(Buf, N);
            ClientIO.ReadBytes(Buf, N, False);
            AUpstream.IOHandler.Write(Buf);
          end;
        end
        else if not ClientIO.Connected then
          Closed := True;
      except
        Closed := True;
      end;
    end;
  finally
    Done.SetEvent;
    Pump.Terminate;
    Pump.WaitFor;
    Pump.Free;
    Done.Free;
  end;
end;

procedure TFastGithubProxy.ServerExecute(AContext: TIdContext);
var
  IO, UpIO: TIdIOHandler;
  Line, Method, Target, Version, Host, HostPort, Path, HeaderLine: string;
  Parts: TArray<string>;
  Port, i: Integer;
  Up: TIdTCPClient;
  Desc: string;
  Headers: TStringList;
begin
  IO := AContext.Connection.IOHandler;
  Up := nil;
  try
    try
      IO.ReadTimeout := 30000;

      try
        Line := IO.ReadLn;
      except
        Exit;
      end;

      Parts := Line.Split([' '], TStringSplitOptions.ExcludeEmpty);
      if Length(Parts) < 3 then
      begin
        IO.WriteLn('HTTP/1.1 400 Bad Request');
        IO.WriteLn('');
        Exit;
      end;

      Method := UpperCase(Parts[0]);
      Target := Parts[1];
      Version := Parts[2];

      Headers := TStringList.Create;
      try
        // 读取完整请求头
        while True do
        begin
          try
            HeaderLine := IO.ReadLn;
          except
            Exit;
          end;
          if HeaderLine = '' then
            Break;
          Headers.Add(HeaderLine);
        end;

        if Method = 'CONNECT' then
        begin
          // ---- HTTPS 隧道 ----
          SplitHostPort(Target, Host, Port, 443);
          if not ConnectUpstream(Host, Port, Up, Desc) then
          begin
            IO.WriteLn('HTTP/1.1 502 Bad Gateway');
            IO.WriteLn('');
            Exit;
          end;
          TInterlocked.Increment(FForwardCount);
          DoLog(Format('CONNECT %s:%d -> %s', [Host, Port, Desc]));
          IO.WriteLn('HTTP/1.1 200 Connection Established');
          IO.WriteLn('');
          Relay(AContext, Up);
        end
        else if Target.StartsWith('http://', True) then
        begin
          // ---- 普通 HTTP 正向代理（绝对 URI）----
          HostPort := Copy(Target, 8, MaxInt);
          i := Pos('/', HostPort);
          if i > 0 then
          begin
            Path := Copy(HostPort, i, MaxInt);
            HostPort := Copy(HostPort, 1, i - 1);
          end
          else
            Path := '/';

          SplitHostPort(HostPort, Host, Port, 80);
          if not ConnectUpstream(Host, Port, Up, Desc) then
          begin
            IO.WriteLn('HTTP/1.1 502 Bad Gateway');
            IO.WriteLn('');
            Exit;
          end;
          TInterlocked.Increment(FForwardCount);
          DoLog(Format('%s %s%s -> %s', [Method, Host, Path, Desc]));

          // 改写为 origin-form 后发给上游
          UpIO := Up.IOHandler;
          UpIO.Write(Format('%s %s %s', [Method, Path, Version]) + #13#10);
          for i := 0 to Headers.Count - 1 do
          begin
            HeaderLine := Headers[i];
            if HeaderLine.StartsWith('Proxy-Connection', True) then
              Continue;
            if HeaderLine.StartsWith('Connection:', True) then
              Continue;
            UpIO.Write(HeaderLine + #13#10);
          end;
          UpIO.Write('Connection: close' + #13#10);
          UpIO.Write(#13#10);

          Relay(AContext, Up);
        end
        else
        begin
          IO.WriteLn('HTTP/1.1 400 Bad Request');
          IO.WriteLn('');
        end;
      finally
        Headers.Free;
      end;
    except
      on E: EIdConnClosedGracefully do
        ; // 客户端提前断开，正常现象
      on E: Exception do
        DoLog('代理异常：' + E.Message);
    end;
  finally
    try
      if Up <> nil then
      begin
        if Up.Connected then
          Up.Disconnect;
        Up.Free;
      end;
      AContext.Connection.Disconnect;
    except
      // 忽略关闭异常
    end;
  end;
end;

end.
