unit uDns;

{
  DNS 客户端，对应 C# 项目 FastGithub.DomainResolve/DnsClient.cs
  原实现依赖 DNS.Client / DNS.Protocol 两个库，这里改为自行拼装与解析 DNS 报文：
    - 支持 UDP 查询（默认 53 端口）与 TCP 查询
    - 支持 A(1) / AAAA(28) 记录
    - 支持域名压缩指针、最小 TTL 提取
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  IdGlobal,
  IdUDPClient,
  IdTCPClient,
  uTypes;

type
  TDnsQueryType = (dqA = 1, dqAAAA = 28);

const
  DNS_PORT = 53;

/// <summary>构造 DNS 查询报文</summary>
function DnsBuildQuery(const ADomain: string; AQueryType: Word; out AId: Word): TIdBytes;

/// <summary>解析 DNS 响应报文</summary>
function DnsParseResponse(const APacket: TIdBytes; AExpectId: Word;
  out AAddresses: TArray<string>; out ATtl: Integer): Boolean;

/// <summary>单次查询（UDP）</summary>
function DnsQueryUdp(const ADnsServer: string; ADnsPort: Integer; const ADomain: string;
  AQueryType: Word; ATimeoutMs: Integer): TDnsResult;

/// <summary>单次查询（TCP）</summary>
function DnsQueryTcp(const ADnsServer: string; ADnsPort: Integer; const ADomain: string;
  AQueryType: Word; ATimeoutMs: Integer): TDnsResult;

/// <summary>
/// 查询域名：先查 A 记录，AIncludeIPv6 为 True 时再查 AAAA 记录并合并
/// </summary>
function DnsResolveDomain(const ADnsServer: string; ADnsPort: Integer; const ADomain: string;
  ATimeoutMs: Integer; AIncludeIPv6: Boolean): TDnsResult;

/// <summary>判断 DNS 服务器 TCP 53 是否可连接（对应 IsDnsAvailableAsync）</summary>
function DnsServerAvailable(const ADnsServer: string; ADnsPort, ATimeoutMs: Integer): Boolean;

implementation

function IpV4ToStr(const Data: TIdBytes; AOffset: Integer): string;
begin
  Result := Format('%d.%d.%d.%d', [Data[AOffset], Data[AOffset + 1],
    Data[AOffset + 2], Data[AOffset + 3]]);
end;

function IpV6ToStr(const Data: TIdBytes; AOffset: Integer): string;
var
  Groups: array[0..7] of Word;
  i, BestStart, BestLen, CurStart, CurLen: Integer;
  Buf: string;
  Compressed: Boolean;
begin
  for i := 0 to 7 do
    Groups[i] := (Data[AOffset + i * 2] shl 8) or Data[AOffset + i * 2 + 1];

  // 找出最长的连续 0 组用于 "::" 压缩
  BestStart := -1;
  BestLen := 0;
  CurStart := -1;
  CurLen := 0;
  for i := 0 to 7 do
  begin
    if Groups[i] = 0 then
    begin
      if CurStart < 0 then
        CurStart := i;
      Inc(CurLen);
      if CurLen > BestLen then
      begin
        BestLen := CurLen;
        BestStart := CurStart;
      end;
    end
    else
    begin
      CurStart := -1;
      CurLen := 0;
    end;
  end;
  if BestLen < 2 then
    BestStart := -1;

  Buf := '';
  Compressed := False;
  i := 0;
  while i <= 7 do
  begin
    if i = BestStart then
    begin
      Buf := Buf + '::';
      Compressed := True;
      Inc(i, BestLen);
      Continue;
    end;
    if (Buf <> '') and (Buf[Length(Buf)] <> ':') then
      Buf := Buf + ':';
    Buf := Buf + IntToHex(Groups[i], 1);
    Inc(i);
  end;
  if Buf = '' then
    Buf := '::';
  Result := LowerCase(Buf);
  if Compressed and (Buf[Length(Buf)] = ':') then
    // 结尾已有 "::"，无需补
    ;
end;

function ReadName(const P: TIdBytes; var APos: Integer): string;
var
  L, SavedPos: Integer;
  Jumped: Boolean;
  Label_: string;
begin
  Result := '';
  Jumped := False;
  SavedPos := 0;

  while APos < Length(P) do
  begin
    L := P[APos];
    if L = 0 then
    begin
      Inc(APos);
      Break;
    end;

    if (L and $C0) = $C0 then
    begin
      if APos + 1 >= Length(P) then
        Break;
      if not Jumped then
        SavedPos := APos + 2;
      APos := ((L and $3F) shl 8) or P[APos + 1];
      Jumped := True;
      Continue;
    end;

    if APos + 1 + L > Length(P) then
      Break;

    SetLength(Label_, L);
    Move(P[APos + 1], Label_[1], L);
    if Result <> '' then
      Result := Result + '.';
    Result := Result + Label_;
    Inc(APos, L + 1);
  end;

  if Jumped then
    APos := SavedPos;
end;

function DnsBuildQuery(const ADomain: string; AQueryType: Word; out AId: Word): TIdBytes;
var
  ms: TMemoryStream;
  Labels: TArray<string>;
  i, j: Integer;
  B: Byte;
begin
  AId := Word(Random(65536));
  ms := TMemoryStream.Create;
  try
    // ---- 头部 12 字节 ----
    B := AId shr 8;         ms.WriteBuffer(B, 1);
    B := AId and $FF;       ms.WriteBuffer(B, 1);
    B := $01;               ms.WriteBuffer(B, 1);   // Flags 高字节：RD=1
    B := $00;               ms.WriteBuffer(B, 1);
    B := $00;               ms.WriteBuffer(B, 1);   // QDCOUNT
    B := $01;               ms.WriteBuffer(B, 1);
    for i := 1 to 6 do
    begin
      B := $00;             ms.WriteBuffer(B, 1);   // AN/NS/AR COUNT
    end;

    // ---- 问题段 ----
    Labels := ADomain.Split(['.']);
    for i := 0 to High(Labels) do
    begin
      if Labels[i] = '' then
        Continue;
      B := Length(Labels[i]);
      ms.WriteBuffer(B, 1);
      for j := 1 to Length(Labels[i]) do
      begin
        B := Byte(Labels[i][j]);
        ms.WriteBuffer(B, 1);
      end;
    end;
    B := $00;               ms.WriteBuffer(B, 1);   // QNAME 结束

    B := AQueryType shr 8;  ms.WriteBuffer(B, 1);   // QTYPE
    B := AQueryType and $FF;ms.WriteBuffer(B, 1);
    B := $00;               ms.WriteBuffer(B, 1);   // QCLASS = IN
    B := $01;               ms.WriteBuffer(B, 1);

    SetLength(Result, ms.Size);
    ms.Position := 0;
    if ms.Size > 0 then
      ms.ReadBuffer(Result[0], ms.Size);
  finally
    ms.Free;
  end;
end;

function DnsParseResponse(const APacket: TIdBytes; AExpectId: Word;
  out AAddresses: TArray<string>; out ATtl: Integer): Boolean;
var
  QdCount, AnCount, i, Pos_, RdLen, Ttl, TypeCode, MinTtl: Integer;
  Flags: Byte;
  List: TStringList;
begin
  Result := False;
  AAddresses := nil;
  ATtl := DNS_MIN_TTL;

  if Length(APacket) < 12 then
    Exit;

  if (((APacket[0] shl 8) or APacket[1]) <> AExpectId) then
    Exit;

  Flags := APacket[2];
  if (Flags and $80) = 0 then        // QR = 0，说明是查询而非响应
    Exit;
  if (APacket[3] and $0F) <> 0 then  // RCODE <> 0
    Exit;

  QdCount := (APacket[4] shl 8) or APacket[5];
  AnCount := (APacket[6] shl 8) or APacket[7];

  Pos_ := 12;
  for i := 1 to QdCount do
  begin
    ReadName(APacket, Pos_);
    Inc(Pos_, 4); // QTYPE + QCLASS
  end;

  List := TStringList.Create;
  try
    MinTtl := MaxInt;
    for i := 1 to AnCount do
    begin
      if Pos_ >= Length(APacket) then
        Break;

      ReadName(APacket, Pos_);
      if Pos_ + 10 > Length(APacket) then
        Break;

      TypeCode := (APacket[Pos_] shl 8) or APacket[Pos_ + 1];
      Inc(Pos_, 2);
      Inc(Pos_, 2); // CLASS
      Ttl := (APacket[Pos_] shl 24) or (APacket[Pos_ + 1] shl 16) or
             (APacket[Pos_ + 2] shl 8) or APacket[Pos_ + 3];
      Inc(Pos_, 4);
      RdLen := (APacket[Pos_] shl 8) or APacket[Pos_ + 1];
      Inc(Pos_, 2);

      if Pos_ + RdLen > Length(APacket) then
        Break;

      case TypeCode of
        1:
          if RdLen = 4 then
            List.Add(IpV4ToStr(APacket, Pos_));
        28:
          if RdLen = 16 then
            List.Add(IpV6ToStr(APacket, Pos_));
      end;

      if ((TypeCode = 1) or (TypeCode = 28)) and (Ttl < MinTtl) then
        MinTtl := Ttl;
      Inc(Pos_, RdLen);
    end;

    List.Duplicates := dupIgnore;
    List.Sort;
    AAddresses := List.ToStringArray;

    if MinTtl <> MaxInt then
    begin
      if MinTtl < DNS_MIN_TTL then
        MinTtl := DNS_MIN_TTL
      else if MinTtl > DNS_MAX_TTL then
        MinTtl := DNS_MAX_TTL;
      ATtl := MinTtl;
    end;

    Result := True;
  finally
    List.Free;
  end;
end;

function DnsQueryUdp(const ADnsServer: string; ADnsPort: Integer; const ADomain: string;
  AQueryType: Word; ATimeoutMs: Integer): TDnsResult;
var
  Id: Word;
  Packet, Resp: TIdBytes;
  Udp: TIdUDPClient;
  N: Integer;
  Addrs: TArray<string>;
  Ttl: Integer;
  Deadline: UInt64;
begin
  Result.Success := False;
  Result.Addresses := nil;
  Result.TimeToLive := DNS_MIN_TTL;

  Packet := DnsBuildQuery(ADomain, AQueryType, Id);
  Udp := TIdUDPClient.Create(nil);
  try
    Udp.Host := ADnsServer;
    Udp.Port := ADnsPort;
    Udp.BufferSize := 4096;
    Udp.ReceiveTimeout := ATimeoutMs;
    try
      Udp.Active := True;
      Udp.SendBuffer(Packet);

      Deadline := TThread.GetTickCount64 + UInt64(ATimeoutMs);
      repeat
        SetLength(Resp, 0);
        N := 0;
        try
          N := Udp.ReceiveBuffer(Resp);
        except
          N := 0;
        end;
        if (N > 0) and DnsParseResponse(Resp, Id, Addrs, Ttl) then
        begin
          Result.Success := True;
          Result.Addresses := Addrs;
          Result.TimeToLive := Ttl;
          Break;
        end;
      until TThread.GetTickCount64 >= Deadline;
    except
      // 忽略网络异常，返回失败
    end;
  finally
    Udp.Active := False;
    Udp.Free;
  end;
end;

function DnsQueryTcp(const ADnsServer: string; ADnsPort: Integer; const ADomain: string;
  AQueryType: Word; ATimeoutMs: Integer): TDnsResult;
var
  Id: Word;
  Packet, Frame, Resp: TIdBytes;
  Tcp: TIdTCPClient;
  Len: Word;
  Addrs: TArray<string>;
  Ttl: Integer;
begin
  Result.Success := False;
  Result.Addresses := nil;
  Result.TimeToLive := DNS_MIN_TTL;

  Packet := DnsBuildQuery(ADomain, AQueryType, Id);
  SetLength(Frame, Length(Packet) + 2);
  Frame[0] := Byte(Length(Packet) shr 8);
  Frame[1] := Byte(Length(Packet) and $FF);
  if Length(Packet) > 0 then
    Move(Packet[0], Frame[2], Length(Packet));

  Tcp := TIdTCPClient.Create(nil);
  try
    Tcp.Host := ADnsServer;
    Tcp.Port := ADnsPort;
    Tcp.ConnectTimeout := ATimeoutMs;
    Tcp.ReadTimeout := ATimeoutMs;
    try
      Tcp.Connect;
      Tcp.IOHandler.Write(Frame);

      Tcp.IOHandler.ReadBytes(Resp, 2, False);
      Len := (Resp[0] shl 8) or Resp[1];
      SetLength(Resp, 0);
      Tcp.IOHandler.ReadBytes(Resp, Len, False);

      if DnsParseResponse(Resp, Id, Addrs, Ttl) then
      begin
        Result.Success := True;
        Result.Addresses := Addrs;
        Result.TimeToLive := Ttl;
      end;
    except
      // 忽略网络异常，返回失败
    end;
  finally
    if Tcp.Connected then
      Tcp.Disconnect;
    Tcp.Free;
  end;
end;

function DnsResolveDomain(const ADnsServer: string; ADnsPort: Integer; const ADomain: string;
  ATimeoutMs: Integer; AIncludeIPv6: Boolean): TDnsResult;

  { 与原实现一致：53 端口优先走 TCP（TcpRequestResolver），失败再退回 UDP }
  function Query(const AQueryType: Word): TDnsResult;
  begin
    Result := DnsQueryTcp(ADnsServer, ADnsPort, ADomain, AQueryType, ATimeoutMs);
    if not Result.Success then
      Result := DnsQueryUdp(ADnsServer, ADnsPort, ADomain, AQueryType,
        ATimeoutMs div 2);
  end;

var
  R1, R2: TDnsResult;
  List: TStringList;
begin
  R1 := Query(Ord(dqA));
  Result := R1;

  if AIncludeIPv6 then
  begin
    R2 := Query(Ord(dqAAAA));
    if R2.Success and (Length(R2.Addresses) > 0) then
    begin
      List := TStringList.Create;
      try
        List.AddStrings(R1.Addresses);
        List.AddStrings(R2.Addresses);
        List.Duplicates := dupIgnore;
        Result.Addresses := List.ToStringArray;
        Result.Success := True;
        if R2.TimeToLive < Result.TimeToLive then
          Result.TimeToLive := R2.TimeToLive;
      finally
        List.Free;
      end;
    end;
  end;
end;

function DnsServerAvailable(const ADnsServer: string; ADnsPort, ATimeoutMs: Integer): Boolean;
var
  Tcp: TIdTCPClient;
begin
  Result := False;
  Tcp := TIdTCPClient.Create(nil);
  try
    Tcp.Host := ADnsServer;
    Tcp.Port := ADnsPort;
    Tcp.ConnectTimeout := ATimeoutMs;
    try
      Tcp.Connect;
      Result := True;
    except
      Result := False;
    end;
    if Tcp.Connected then
      Tcp.Disconnect;
  finally
    Tcp.Free;
  end;
end;

end.
