unit uHosts;

{
  hosts 文件管理与系统设置，对应 C# 项目 FastGithub.PacketIntercept：
    - HostsConflictSolver：把与加速域名冲突的 hosts 行注释掉
    - 本移植新增的 hosts 写入/备份/恢复（原项目用 WinDivert 驱动劫持，Delphi 版改用 hosts 方案）
  以及 FastGithub.Configuration.GlobalListener 里的 DNS 缓存刷新
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Win.Registry,
  Winapi.Windows,
  uTypes,
  uConfig;

type
  THostsEntry = record
    Domain: string;
    IP: string;
  end;
  THostsEntries = TArray<THostsEntry>;

/// <summary>测试用：非空时覆盖 hosts 文件路径</summary>
var
  HostsPathOverride: string = '';

/// <summary>%SystemRoot%\System32\drivers\etc\hosts</summary>
function HostsFilePath: string;

/// <summary>备份文件路径</summary>
function HostsBackupPath: string;

/// <summary>是否存在备份（即是否已被本程序修改过）</summary>
function HasHostsBackup: Boolean;

/// <summary>备份原始 hosts（仅第一次修改前备份）</summary>
function BackupHosts(out AError: string): Boolean;

/// <summary>把条目写入 hosts（自动备份、替换旧区块）</summary>
function ApplyHosts(const AEntries: THostsEntries; out AError: string): Boolean;

/// <summary>从备份恢复 hosts，并删除备份文件</summary>
function RestoreHosts(out AError: string): Boolean;

/// <summary>注释掉与加速域名冲突的 hosts 行，返回处理行数</summary>
function CommentConflicts(AConfig: TFastGithubConfig; out ACount: Integer): Boolean;

/// <summary>刷新 Windows DNS 解析缓存（DnsFlushResolverCache）</summary>
procedure FlushDnsCache;

/// <summary>当前进程是否以管理员权限运行</summary>
function IsElevated: Boolean;

implementation

function HostsFilePath: string;
begin
  if HostsPathOverride <> '' then
    Exit(HostsPathOverride);
  Result := IncludeTrailingPathDelimiter(GetEnvironmentVariable('SystemRoot')) +
    'System32\drivers\etc\hosts';
end;

function HostsBackupPath: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + 'hosts.fastgithub.bak';
end;

function HasHostsBackup: Boolean;
begin
  Result := FileExists(HostsBackupPath);
end;

function IsElevated: Boolean;
var
  Token: THandle;
  Elevation: TTokenElevation;
  ReturnLength: DWORD;
begin
  Result := False;
  if not OpenProcessToken(GetCurrentProcess, TOKEN_QUERY, Token) then
    Exit;
  try
    if GetTokenInformation(Token, TokenElevation, @Elevation, SizeOf(Elevation), ReturnLength) then
      Result := Elevation.TokenIsElevated <> 0;
  finally
    CloseHandle(Token);
  end;
end;

function BackupHosts(out AError: string): Boolean;
begin
  AError := '';
  try
    if not HasHostsBackup then
      if not CopyFile(PChar(HostsFilePath), PChar(HostsBackupPath), True) then
      begin
        AError := SysErrorMessage(GetLastError);
        Exit(False);
      end;
    Result := True;
  except
    on E: Exception do
    begin
      AError := E.Message;
      Result := False;
    end;
  end;
end;

function ReadHostsLines: TStringList;
begin
  Result := TStringList.Create;
  try
    if FileExists(HostsFilePath) then
      Result.LoadFromFile(HostsFilePath, TEncoding.ANSI);
  except
    on E: Exception do
    begin
      Result.Free;
      raise;
    end;
  end;
end;

function WriteHostsLines(ALines: TStringList; out AError: string): Boolean;
begin
  AError := '';
  try
    ALines.SaveToFile(HostsFilePath, TEncoding.ANSI);
    Result := True;
  except
    on E: Exception do
    begin
      AError := E.Message + '（请以管理员身份运行）';
      Result := False;
    end;
  end;
end;

function ApplyHosts(const AEntries: THostsEntries; out AError: string): Boolean;
var
  Lines: TStringList;
  Out_: TStringList;
  i: Integer;
  InBlock: Boolean;
  Line: string;
begin
  Result := False;
  if not BackupHosts(AError) then
    Exit;

  Lines := ReadHostsLines;
  Out_ := TStringList.Create;
  try
    InBlock := False;
    for i := 0 to Lines.Count - 1 do
    begin
      Line := Lines[i];
      if Pos(HOSTS_BEGIN_MARK, Line) = 1 then
      begin
        InBlock := True;
        Continue;
      end;
      if InBlock then
      begin
        if Pos(HOSTS_END_MARK, Line) = 1 then
          InBlock := False;
        Continue;
      end;
      Out_.Add(Line);
    end;

    // 去掉尾部空行后追加新区块
    while (Out_.Count > 0) and (Trim(Out_[Out_.Count - 1]) = '') do
      Out_.Delete(Out_.Count - 1);

    Out_.Add('');
    Out_.Add(HOSTS_BEGIN_MARK);
    Out_.Add('# 由 FastGithub Delphi 生成，恢复请使用"恢复 Hosts"按钮');
    for i := 0 to High(AEntries) do
      if (AEntries[i].IP <> '') and (AEntries[i].Domain <> '') then
        Out_.Add(Format('%-16s %s', [AEntries[i].IP, AEntries[i].Domain]));
    Out_.Add(HOSTS_END_MARK);

    Result := WriteHostsLines(Out_, AError);
    if Result then
      FlushDnsCache;
  finally
    Lines.Free;
    Out_.Free;
  end;
end;

function RestoreHosts(out AError: string): Boolean;
begin
  AError := '';
  Result := False;
  if not HasHostsBackup then
  begin
    AError := '没有找到 hosts 备份文件，无法恢复';
    Exit;
  end;

  if not CopyFile(PChar(HostsBackupPath), PChar(HostsFilePath), False) then
  begin
    AError := SysErrorMessage(GetLastError) + '（请以管理员身份运行）';
    Exit;
  end;

  DeleteFile(PChar(HostsBackupPath));
  FlushDnsCache;
  Result := True;
end;

function CommentConflicts(AConfig: TFastGithubConfig; out ACount: Integer): Boolean;
var
  Lines: TStringList;
  i: Integer;
  Items: TArray<string>;
  Line, Domain, Error_: string;
  Changed: Boolean;
begin
  Result := False;
  ACount := 0;
  if not FileExists(HostsFilePath) then
    Exit;

  Lines := ReadHostsLines;
  try
    Changed := False;
    for i := 0 to Lines.Count - 1 do
    begin
      Line := Lines[i];
      if (Trim(Line) = '') or Line.TrimLeft.StartsWith('#') then
        Continue;

      Items := Line.Split([' ', #9], TStringSplitOptions.ExcludeEmpty);
      if Length(Items) < 2 then
        Continue;

      Domain := Items[1];
      if AConfig.IsProxyDomain(Domain) then
      begin
        Lines[i] := '# ' + Line;
        Inc(ACount);
        Changed := True;
      end;
    end;

    if Changed then
      Result := WriteHostsLines(Lines, Error_)
    else
      Result := True;
  finally
    Lines.Free;
  end;
end;

procedure FlushDnsCache;
type
  TDnsFlushProc = procedure; stdcall;
var
  hLib: THandle;
  Proc: TDnsFlushProc;
begin
  hLib := LoadLibrary('dnsapi.dll');
  if hLib <> 0 then
  begin
    try
      Proc := GetProcAddress(hLib, 'DnsFlushResolverCache');
      if Assigned(Proc) then
        Proc;
    finally
      FreeLibrary(hLib);
    end;
  end;
end;

end.
