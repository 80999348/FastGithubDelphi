program TestProxy;

{ 代理功能集成测试：启动本地代理，用原始 TCP 模拟浏览器请求
  1) CONNECT github.com:443  —— 验证 HTTPS 隧道与"最快 IP"替换
  2) GET http://github.com/  —— 验证普通 HTTP 正向代理 }
{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  IdTCPClient,
  IdIOHandler,
  IdGlobal,
  uTypes,
  uConfig,
  uDns,
  uResolver,
  uProxy;

const
  TEST_PORT = 38458;

function SendRaw(const ARequest: string): string;
var
  Tcp: TIdTCPClient;
  Line: string;
  n: Integer;
begin
  Result := '';
  Tcp := TIdTCPClient.Create(nil);
  try
    Tcp.Host := '127.0.0.1';
    Tcp.Port := TEST_PORT;
    Tcp.ConnectTimeout := 5000;
    Tcp.ReadTimeout := 20000;
    Tcp.Connect;
    Tcp.IOHandler.Write(ARequest);

    try
      for n := 1 to 20 do
      begin
        Line := Tcp.IOHandler.ReadLn;
        Result := Result + Line + sLineBreak;
        if Line = '' then
          Break;
      end;
    except
      on E: Exception do
        Result := Result + '(读取结束: ' + E.ClassName + ')';
    end;

    if Tcp.Connected then
      Tcp.Disconnect;
  finally
    Tcp.Free;
  end;
end;

var
  Config: TFastGithubConfig;
  Resolver: TResolver;
  Proxy: TFastGithubProxy;
  Err, Resp, Req: string;
  i: Integer;

begin
  Config := TFastGithubConfig.Create(ExtractFilePath(ParamStr(0)) + 'test.ini');
  Config.Load;
  Resolver := TResolver.Create(Config,
    procedure(const AMessage: string)
    begin
      Writeln('  [log] ', AMessage);
    end);
  Proxy := TFastGithubProxy.Create(Config, Resolver,
    procedure(const AMessage: string)
    begin
      Writeln('  [proxy] ', AMessage);
    end);
  try
    // serve 模式：常驻运行，供外部客户端（curl/浏览器）测试
    if (ParamCount >= 1) and SameText(ParamStr(1), 'serve') then
    begin
      if not Proxy.Start(StrToIntDef(ParamStr(2), 38457), Err) then
      begin
        Writeln('启动代理失败：', Err);
        ExitCode := 1;
        Exit;
      end;
      Writeln('READY');
      Sleep(StrToIntDef(ParamStr(3), 30) * 1000);
      Exit;
    end;

    if not Proxy.Start(TEST_PORT, Err) then
    begin
      Writeln('启动代理失败：', Err);
      ExitCode := 1;
      Exit;
    end;
    Writeln('代理已启动于 127.0.0.1:', TEST_PORT);

    Writeln('--- 1) CONNECT github.com:443 ---');
    Resp := SendRaw('CONNECT github.com:443 HTTP/1.1'#13#10'Host: github.com:443'#13#10#13#10);
    Writeln(Resp);
    Writeln('CONNECT 测试：', BoolToStr(Pos('200 Connection Established', Resp) > 0, True));

    Writeln('--- 2) GET http://github.com/ ---');
    Req := 'GET http://github.com/ HTTP/1.1' + #13#10 + 'Host: github.com' + #13#10 +
      'User-Agent: FastGithubDelphiTest' + #13#10 + #13#10;
    Resp := SendRaw(Req);
    Writeln(Copy(Resp, 1, 300));
    Writeln('HTTP 测试：', BoolToStr(Pos('HTTP/1.', Resp) > 0, True));

    Sleep(300);
    Writeln('累计转发：', Proxy.ForwardCount);
  finally
    Proxy.Free;
    Resolver.Free;
    Config.Free;
  end;
  Writeln('done.');
end.
