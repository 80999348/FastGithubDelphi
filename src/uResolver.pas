unit uResolver;

{
  域名解析 + 测速，对应 C# 项目 FastGithub.DomainResolve：
    - DomainResolver ：多 DNS 服务器依次解析，结果带缓存
    - IPAddressService：并行 TCP 连接测速，按时延升序排列
  对外只暴露"取最快 IP"和"取全部候选 IP（带时延）"两个能力。
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Diagnostics,
  System.Generics.Collections,
  System.Generics.Defaults,
  Winapi.Windows,
  Winapi.Winsock2,
  uTypes,
  uDns,
  uConfig;

type
  TMeasureThread = class(TThread)
  private
    FIP: string;
    FPort: Integer;
    FTimeoutMs: Integer;
    FLatency: Integer;
  protected
    procedure Execute; override;
  public
    constructor Create(const AIP: string; APort, ATimeoutMs: Integer);
    property IP: string read FIP;
    property Latency: Integer read FLatency;
  end;

/// <summary>
/// 非阻塞 connect + select 测速（毫秒），失败返回 LATENCY_UNREACHABLE
/// 说明：Indy 的 ConnectTimeout 采用异步连接，无法反映真实连接耗时，故直接用 WinSock
/// </summary>
function ConnectLatency(const AIP: string; APort, ATimeoutMs: Integer): Integer;

type
  TCacheEntry = record
    Addresses: TArray<string>;
    ExpireAt: TDateTime;
  end;

  TAvailEntry = record
    Available: Boolean;
    ExpireAt: TDateTime;
  end;

  TResolver = class
  private
    FConfig: TFastGithubConfig;
    FLog: TLogProc;
    FCache: TDictionary<string, TCacheEntry>;
    FAvailable: TDictionary<string, TAvailEntry>;
    FLock: TCriticalSection;
    function LookupWithCache(const ADnsServer, ADomain: string): TArray<string>;
    function IsServerAvailable(const ADnsServer: string): Boolean;
    function LookupAll(const ADomain: string): TArray<string>;
  public
    constructor Create(AConfig: TFastGithubConfig; ALog: TLogProc);
    destructor Destroy; override;

    /// <summary>返回按连接时延升序排列的 IP（不可连接的被剔除）</summary>
    function ResolveSorted(const ADomain: string; APort: Integer): TResolvedIPs;

    /// <summary>返回最快的 IP，失败返回空串</summary>
    function ResolveFastest(const ADomain: string; APort: Integer;
      out ALatencyMs: Integer): string;

    /// <summary>测速单个 IP 端口的连接时延（毫秒），失败返回 LATENCY_UNREACHABLE</summary>
    class function MeasureLatency(const AIP: string; APort, ATimeoutMs: Integer): Integer;

    /// <summary>清空 DNS 缓存</summary>
    procedure ClearCache;
  end;

implementation

function ConnectLatency(const AIP: string; APort, ATimeoutMs: Integer): Integer;
type
  // 与 WinSock 的 fd_set 内存布局一致，避免不同版本 RTL 的 FD_SET/FD_ZERO 差异
  TMyFDSet = record
    fd_count: Cardinal;
    fd_array: array[0..63] of TSocket;
  end;
var
  S: TSocket;
  Addr: TSockAddr;
  PIn: PSockAddrIn;
  NonBlock: u_long;
  WSet: TMyFDSet;
  TV: TTimeVal;
  Res, Err, Len: Integer;
  Watch: TStopwatch;
begin
  Result := LATENCY_UNREACHABLE;

  FillChar(Addr, SizeOf(Addr), 0);
  PIn := PSockAddrIn(@Addr);
  PIn.sin_family := AF_INET;
  PIn.sin_port := htons(APort);
  PIn.sin_addr.S_addr := inet_addr(PAnsiChar(AnsiString(AIP)));
  if PIn.sin_addr.S_addr = INADDR_NONE then
    Exit; // 非 IPv4 地址暂不测速

  S := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if S = INVALID_SOCKET then
    Exit;
  try
    NonBlock := 1;
    ioctlsocket(S, Longint(FIONBIO), NonBlock);

    Watch := TStopwatch.StartNew;
    Res := Winapi.Winsock2.connect(S, Addr, SizeOf(Addr));
    if Res = SOCKET_ERROR then
    begin
      Err := WSAGetLastError;
      if Err <> WSAEWOULDBLOCK then
        Exit;

      WSet.fd_count := 1;
      WSet.fd_array[0] := S;
      TV.tv_sec := ATimeoutMs div 1000;
      TV.tv_usec := (ATimeoutMs mod 1000) * 1000;
      Res := select(0, nil, PFDSet(@WSet), nil, @TV);
      if Res <= 0 then
        Exit; // 超时或错误

      Err := 0;
      Len := SizeOf(Err);
      if getsockopt(S, SOL_SOCKET, SO_ERROR, @Err, Len) <> 0 then
        Exit;
      if Err <> 0 then
        Exit; // 连接被拒绝 / 不可达
    end;
    Watch.Stop;
    Result := Integer(Watch.ElapsedMilliseconds);
  finally
    closesocket(S);
  end;
end;

{ TMeasureThread }

constructor TMeasureThread.Create(const AIP: string; APort, ATimeoutMs: Integer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FIP := AIP;
  FPort := APort;
  FTimeoutMs := ATimeoutMs;
  FLatency := LATENCY_UNREACHABLE;
end;

procedure TMeasureThread.Execute;
begin
  FLatency := ConnectLatency(FIP, FPort, FTimeoutMs);
end;

{ TResolver }

constructor TResolver.Create(AConfig: TFastGithubConfig; ALog: TLogProc);
begin
  inherited Create;
  FConfig := AConfig;
  FLog := ALog;
  FCache := TDictionary<string, TCacheEntry>.Create;
  FAvailable := TDictionary<string, TAvailEntry>.Create;
  FLock := TCriticalSection.Create;
end;

destructor TResolver.Destroy;
begin
  FCache.Free;
  FAvailable.Free;
  FLock.Free;
  inherited;
end;

procedure TResolver.ClearCache;
begin
  FLock.Enter;
  try
    FCache.Clear;
  finally
    FLock.Leave;
  end;
end;

class function TResolver.MeasureLatency(const AIP: string; APort, ATimeoutMs: Integer): Integer;
begin
  Result := ConnectLatency(AIP, APort, ATimeoutMs);
end;

function TResolver.LookupWithCache(const ADnsServer, ADomain: string): TArray<string>;
var
  Key: string;
  Entry: TCacheEntry;
  R: TDnsResult;
  Now_: TDateTime;
begin
  Key := LowerCase(ADnsServer) + '/' + LowerCase(ADomain);
  Now_ := Now;

  FLock.Enter;
  try
    if FCache.TryGetValue(Key, Entry) and (Entry.ExpireAt > Now_) then
      Exit(Entry.Addresses);
  finally
    FLock.Leave;
  end;

  R := DnsResolveDomain(ADnsServer, DNS_PORT, ADomain, DNS_TIMEOUT_MS, FConfig.EnableIPv6);

  Entry.Addresses := R.Addresses;
  if R.Success then
    Entry.ExpireAt := Now_ + (R.TimeToLive / SecsPerDay)
  else
    Entry.ExpireAt := Now_ + (30 / SecsPerDay); // 失败缓存 30 秒，避免反复超时

  FLock.Enter;
  try
    FCache.AddOrSetValue(Key, Entry);
  finally
    FLock.Leave;
  end;

  Result := Entry.Addresses;
end;

function TResolver.IsServerAvailable(const ADnsServer: string): Boolean;
var
  Entry: TAvailEntry;
begin
  FLock.Enter;
  try
    if FAvailable.TryGetValue(ADnsServer, Entry) and (Entry.ExpireAt > Now) then
      Exit(Entry.Available);
  finally
    FLock.Leave;
  end;

  // 对应 C# 的 IsDnsAvailableAsync：先测 TCP 53 是否可连
  Entry.Available := DnsServerAvailable(ADnsServer, DNS_PORT, 1000);
  Entry.ExpireAt := Now + (5 / MinsPerDay);

  FLock.Enter;
  try
    FAvailable.AddOrSetValue(ADnsServer, Entry);
  finally
    FLock.Leave;
  end;

  if (not Entry.Available) and Assigned(FLog) then
    FLog(Format('DNS 服务器 %s 不可用，已跳过（5 分钟内不再尝试）', [ADnsServer]));

  Result := Entry.Available;
end;

function TResolver.LookupAll(const ADomain: string): TArray<string>;
var
  List: TStringList;
  i: Integer;
  Addrs: TArray<string>;
  Server: string;
  Used: Boolean;
begin
  List := TStringList.Create;
  try
    List.Sorted := True;
    List.Duplicates := dupIgnore;
    Used := False;

    // 对应 GetDnsServersAsync：按配置顺序尝试所有 DNS 服务器
    for i := 0 to High(FConfig.DnsServers) do
    begin
      Server := Trim(FConfig.DnsServers[i]);
      if (Server = '') or (not IsServerAvailable(Server)) then
        Continue;

      Addrs := LookupWithCache(Server, ADomain);
      if Length(Addrs) > 0 then
      begin
        Used := True;
        List.AddStrings(Addrs);
        if List.Count >= 16 then
          Break; // 候选过多无意义
      end;
    end;

    if (not Used) and Assigned(FLog) then
      FLog(Format('%s: 所有 DNS 服务器解析失败', [ADomain]));

    Result := List.ToStringArray;
  finally
    List.Free;
  end;
end;

function TResolver.ResolveSorted(const ADomain: string; APort: Integer): TResolvedIPs;
var
  Candidates: TArray<string>;
  Threads: array of TMeasureThread;
  i, N: Integer;
  Comparer: IComparer<TResolvedIP>;
begin
  Result := nil;
  Candidates := LookupAll(ADomain);
  N := Length(Candidates);
  if N = 0 then
    Exit;

  // 并行 TCP 连接测速（对应 IPAddressService.GetAddressesAsync）
  SetLength(Threads, N);
  for i := 0 to N - 1 do
  begin
    Threads[i] := TMeasureThread.Create(Candidates[i], APort, CONNECT_TIMEOUT_MS);
    Threads[i].Start;
  end;

  SetLength(Result, N);
  try
    for i := 0 to N - 1 do
    begin
      Threads[i].WaitFor;
      Result[i].IP := Threads[i].IP;
      Result[i].LatencyMs := Threads[i].Latency;
    end;
  finally
    for i := 0 to N - 1 do
      Threads[i].Free;
  end;

  // 按时延升序，不可连接的排最后
  Comparer := TComparer<TResolvedIP>.Construct(
    function(const L, R: TResolvedIP): Integer
    var
      LL, RL: Integer;
    begin
      LL := L.LatencyMs;
      RL := R.LatencyMs;
      if LL < 0 then
        LL := MaxInt;
      if RL < 0 then
        RL := MaxInt;
      Result := LL - RL;
    end);
  TArray.Sort<TResolvedIP>(Result, Comparer);
end;

function TResolver.ResolveFastest(const ADomain: string; APort: Integer;
  out ALatencyMs: Integer): string;
var
  List: TResolvedIPs;
begin
  Result := '';
  ALatencyMs := LATENCY_UNREACHABLE;
  List := ResolveSorted(ADomain, APort);
  if (Length(List) > 0) and (List[0].LatencyMs >= 0) then
  begin
    Result := List[0].IP;
    ALatencyMs := List[0].LatencyMs;
  end;
end;

var
  GWsaData: TWSAData;

initialization
  // 确保 WinSock 已初始化（测速直接使用 WinSock API）
  WSAStartup($0202, GWsaData);

end.
