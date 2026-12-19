program TestResolver;

{ 核心库自测程序：验证 DNS 报文解析 + 多 DNS 解析 + 并行测速 }
{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  uTypes,
  uConfig,
  uDns,
  uResolver;

var
  Config: TFastGithubConfig;
  Resolver: TResolver;
  Domain: string;
  List: TResolvedIPs;
  i: Integer;
  R: TDnsResult;

begin
  ReportMemoryLeaksOnShutdown := True;
  Config := TFastGithubConfig.Create(ExtractFilePath(ParamStr(0)) + 'test.ini');
  Config.Load;
  try
    Resolver := TResolver.Create(Config,
      procedure(const AMessage: string)
      begin
        Writeln('[log] ', AMessage);
      end);
    try
      Domain := 'github.com';
      if ParamCount >= 1 then
        Domain := ParamStr(1);

      Writeln('DNS servers: ', string.Join(', ', Config.DnsServers));
      Writeln('--- 单 DNS 查询 (114.114.114.114) ---');
      R := DnsResolveDomain('114.114.114.114', 53, Domain, 4000, False);
      Writeln('success=', R.Success, ' ttl=', R.TimeToLive,
        ' addrs=', string.Join(' ', R.Addresses));

      Writeln('--- 全 DNS 汇总 + 测速 ---');
      List := Resolver.ResolveSorted(Domain, 443);
      for i := 0 to High(List) do
        Writeln(Format('  %-40s %s ms', [List[i].IP, IntToStr(List[i].LatencyMs)]));

      Writeln('--- 最快 IP ---');
      Writeln('  ', Resolver.ResolveFastest(Domain, 443, i), ' (', i, ' ms)');
    finally
      Resolver.Free;
    end;
  finally
    Config.Free;
  end;

  Writeln('done.');
end.
