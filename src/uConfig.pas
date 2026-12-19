unit uConfig;

{
  配置服务，对应 C# 项目 FastGithub.Configuration：
    - DomainPattern  ：域名通配表达式（'*' 匹配除 '.' 外的 0~n 个字符）
    - DomainConfig   ：单域名配置（本移植只保留与"解析/代理"相关的部分）
    - FastGithubConfig：整体配置 + 域名匹配缓存
  配置来源由 appsettings*.json 改为 fastgithub.ini（无需第三方 JSON 库）
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.IniFiles,
  System.Generics.Collections;

type
  /// <summary>域名通配表达式，对应 FastGithub.Configuration.DomainPattern</summary>
  TDomainPattern = class
  private
    FPattern: string;
  public
    constructor Create(const APattern: string);
    /// <summary>域是否匹配本表达式，忽略大小写</summary>
    function IsMatch(const ADomain: string): Boolean;
    property Pattern: string read FPattern;
  end;

  TFastGithubConfig = class
  private
    FFileName: string;
    FHttpProxyPort: Integer;
    FUseHosts: Boolean;
    FSetSystemProxy: Boolean;
    FEnableIPv6: Boolean;
    FDnsServers: TArray<string>;
    FProxyPatterns: TArray<string>;
    FHostsDomains: TArray<string>;
    FDomainPatterns: TObjectList<TDomainPattern>;
    procedure RebuildPatterns;
    procedure LoadDefaults;
  public
    constructor Create(const AFileName: string = '');
    destructor Destroy; override;

    /// <summary>加载 ini，文件不存在时按默认值创建</summary>
    procedure Load;
    /// <summary>把当前配置写回 ini</summary>
    procedure Save;

    /// <summary>是否属于需要加速的域名（对应 FastGithubConfig.IsMatch）</summary>
    function IsProxyDomain(const ADomain: string): Boolean;
    function MatchPattern(const ADomain: string): string;

    /// <summary>默认 ini 文件名（可执行文件目录下 fastgithub.ini）</summary>
    class function DefaultFileName: string;

    property FileName: string read FFileName;
    property HttpProxyPort: Integer read FHttpProxyPort write FHttpProxyPort;
    property UseHosts: Boolean read FUseHosts write FUseHosts;
    property SetSystemProxy: Boolean read FSetSystemProxy write FSetSystemProxy;
    property EnableIPv6: Boolean read FEnableIPv6 write FEnableIPv6;
    property DnsServers: TArray<string> read FDnsServers write FDnsServers;
    property ProxyPatterns: TArray<string> read FProxyPatterns;
    property HostsDomains: TArray<string> read FHostsDomains;
  end;

/// <summary>通配匹配：'*' 匹配除 '.' 之外的任意字符序列</summary>
function WildcardMatch(const APattern, AText: string): Boolean;

implementation

function WildcardMatch(const APattern, AText: string): Boolean;
var
  P, T, StarP, StarT: Integer;
  Ch: Char;
begin
  P := 1;
  T := 1;
  StarP := 0;
  StarT := 0;

  while T <= Length(AText) do
  begin
    if (P <= Length(APattern)) and (APattern[P] = '*') then
    begin
      StarP := P;
      StarT := T;
      Inc(P);
    end
    else if (P <= Length(APattern)) and (UpCase(APattern[P]) = UpCase(AText[T])) then
    begin
      Inc(P);
      Inc(T);
    end
    else if StarP > 0 then
    begin
      // 星号只能吞掉非 '.' 的字符（与 C# 版语义一致）
      Ch := AText[StarT];
      if Ch = '.' then
        Exit(False);
      Inc(StarT);
      T := StarT;
      P := StarP + 1;
    end
    else
      Exit(False);
  end;

  while (P <= Length(APattern)) and (APattern[P] = '*') do
    Inc(P);

  Result := P > Length(APattern);
end;

{ TDomainPattern }

constructor TDomainPattern.Create(const APattern: string);
begin
  inherited Create;
  FPattern := Trim(APattern);
end;

function TDomainPattern.IsMatch(const ADomain: string): Boolean;
begin
  Result := WildcardMatch(FPattern, ADomain);
end;

{ TFastGithubConfig }

class function TFastGithubConfig.DefaultFileName: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + 'fastgithub.ini';
end;

constructor TFastGithubConfig.Create(const AFileName: string);
begin
  inherited Create;
  if AFileName = '' then
    FFileName := DefaultFileName
  else
    FFileName := AFileName;
  FDomainPatterns := TObjectList<TDomainPattern>.Create(True);
  LoadDefaults;
end;

destructor TFastGithubConfig.Destroy;
begin
  FDomainPatterns.Free;
  inherited;
end;

procedure TFastGithubConfig.LoadDefaults;
begin
  FHttpProxyPort := 38457;
  FUseHosts := True;
  FSetSystemProxy := True;
  FEnableIPv6 := False;
  FDnsServers := TArray<string>.Create('8.8.8.8', '119.29.29.29', '114.114.114.114');

  // 对应 appsettings.github.json / appsettings.fastly.json 中的域名集合
  FProxyPatterns := TArray<string>.Create(
    'github.com',
    'api.github.com',
    'githubstatus.com',
    'gist.github.com',
    'vscode-auth.github.com',
    '*.github.com',
    '*.github.io',
    '*.githubapp.com',
    '*.githubassets.com',
    '*.githubusercontent.com',
    'github.global.ssl.fastly.net',
    '*.fastly.net',
    'assets-cdn.github.com',
    'raw.githubusercontent.com',
    'objects.githubusercontent.com',
    'codeload.github.com',
    'avatars.githubusercontent.com',
    'camo.githubusercontent.com',
    'user-images.githubusercontent.com',
    'collector.github.com',
    'api.github.com',
    'pipelines.actions.githubusercontent.com',
    'github-cloud.s3.amazonaws.com',
    '*.s3.amazonaws.com');

  // hosts 只能写具体域名（不能写通配），这里给出常用清单
  FHostsDomains := TArray<string>.Create(
    'github.com',
    'api.github.com',
    'gist.github.com',
    'githubstatus.com',
    'github.githubassets.com',
    'avatars.githubusercontent.com',
    'camo.githubusercontent.com',
    'user-images.githubusercontent.com',
    'raw.githubusercontent.com',
    'objects.githubusercontent.com',
    'codeload.github.com',
    'collector.github.com',
    'github.global.ssl.fastly.net');

  RebuildPatterns;
end;

procedure TFastGithubConfig.RebuildPatterns;
var
  i: Integer;
begin
  FDomainPatterns.Clear;
  for i := 0 to High(FProxyPatterns) do
    if Trim(FProxyPatterns[i]) <> '' then
      FDomainPatterns.Add(TDomainPattern.Create(FProxyPatterns[i]));
end;

procedure TFastGithubConfig.Load;
var
  Ini: TIniFile;
  S: string;
  List: TStringList;
  i: Integer;
begin
  if not FileExists(FFileName) then
  begin
    Save; // 首次运行生成默认配置
    Exit;
  end;

  Ini := TIniFile.Create(FFileName);
  try
    FHttpProxyPort := Ini.ReadInteger('General', 'HttpProxyPort', FHttpProxyPort);
    FUseHosts := Ini.ReadBool('General', 'UseHosts', FUseHosts);
    FSetSystemProxy := Ini.ReadBool('General', 'SetSystemProxy', FSetSystemProxy);
    FEnableIPv6 := Ini.ReadBool('General', 'EnableIPv6', FEnableIPv6);

    S := Ini.ReadString('General', 'DnsServers', '');
    if S <> '' then
      FDnsServers := S.Split([',', ';']);

    List := TStringList.Create;
    try
      Ini.ReadSectionValues('ProxyDomains', List);
      if List.Count > 0 then
      begin
        SetLength(FProxyPatterns, List.Count);
        for i := 0 to List.Count - 1 do
          FProxyPatterns[i] := Trim(List.ValueFromIndex[i]);
      end;

      List.Clear;
      Ini.ReadSectionValues('HostsDomains', List);
      if List.Count > 0 then
      begin
        SetLength(FHostsDomains, List.Count);
        for i := 0 to List.Count - 1 do
          FHostsDomains[i] := Trim(List.ValueFromIndex[i]);
      end;
    finally
      List.Free;
    end;
  finally
    Ini.Free;
  end;

  RebuildPatterns;
end;

procedure TFastGithubConfig.Save;
var
  Ini: TIniFile;
  i: Integer;
begin
  ForceDirectories(ExtractFilePath(FFileName));
  Ini := TIniFile.Create(FFileName);
  try
    Ini.WriteInteger('General', 'HttpProxyPort', FHttpProxyPort);
    Ini.WriteBool('General', 'UseHosts', FUseHosts);
    Ini.WriteBool('General', 'SetSystemProxy', FSetSystemProxy);
    Ini.WriteBool('General', 'EnableIPv6', FEnableIPv6);
    Ini.WriteString('General', 'DnsServers', string.Join(',', FDnsServers));

    Ini.EraseSection('ProxyDomains');
    for i := 0 to High(FProxyPatterns) do
      Ini.WriteString('ProxyDomains', Format('P%.3d', [i + 1]), FProxyPatterns[i]);

    Ini.EraseSection('HostsDomains');
    for i := 0 to High(FHostsDomains) do
      Ini.WriteString('HostsDomains', Format('H%.3d', [i + 1]), FHostsDomains[i]);
  finally
    Ini.Free;
  end;
end;

function TFastGithubConfig.MatchPattern(const ADomain: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to FDomainPatterns.Count - 1 do
    if FDomainPatterns[i].IsMatch(ADomain) then
      Exit(FDomainPatterns[i].Pattern);
end;

function TFastGithubConfig.IsProxyDomain(const ADomain: string): Boolean;
begin
  Result := MatchPattern(ADomain) <> '';
end;

end.
