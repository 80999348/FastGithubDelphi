unit uSystem;

{
  系统级设置：系统代理（对应原项目 AppHostedService 的"设置系统自动代理"提示）
  以及 Internet 选项刷新。
}

interface

uses
  System.SysUtils,
  System.Win.Registry,
  Winapi.Windows,
  Winapi.ShellAPI,
  Winapi.WinInet;

const
  INTERNET_SETTINGS_KEY = 'Software\Microsoft\Windows\CurrentVersion\Internet Settings';

/// <summary>开启/关闭系统代理，AServer 形如 127.0.0.1:38457</summary>
function SetSystemProxy(AEnable: Boolean; const AServer: string): Boolean;

/// <summary>读取系统代理开关</summary>
function GetSystemProxyEnabled: Boolean;

/// <summary>读取系统代理服务器</summary>
function GetSystemProxyServer: string;

/// <summary>读取"请勿对以下列条目开头的地址使用代理"</summary>
function GetSystemProxyOverride: string;

/// <summary>通知系统代理设置已变更</summary>
procedure RefreshInternetSettings;

/// <summary>用默认浏览器打开 URL</summary>
procedure OpenUrl(const AUrl: string);

implementation

procedure RefreshInternetSettings;
begin
  InternetSetOption(nil, INTERNET_OPTION_SETTINGS_CHANGED, nil, 0);
  InternetSetOption(nil, INTERNET_OPTION_REFRESH, nil, 0);
end;

function SetSystemProxy(AEnable: Boolean; const AServer: string): Boolean;
var
  Reg: TRegistry;
begin
  Result := False;
  Reg := TRegistry.Create(KEY_READ or KEY_WRITE);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if not Reg.OpenKey(INTERNET_SETTINGS_KEY, False) then
      Exit;
    try
      if AEnable then
      begin
        Reg.WriteString('ProxyServer', AServer);
        Reg.WriteInteger('ProxyEnable', 1);
      end
      else
        Reg.WriteInteger('ProxyEnable', 0);
      Result := True;
    finally
      Reg.CloseKey;
    end;
  finally
    Reg.Free;
  end;
  if Result then
    RefreshInternetSettings;
end;

function GetSystemProxyEnabled: Boolean;
var
  Reg: TRegistry;
begin
  Result := False;
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly(INTERNET_SETTINGS_KEY) then
      try
        Result := Reg.ReadInteger('ProxyEnable') <> 0;
      finally
        Reg.CloseKey;
      end;
  finally
    Reg.Free;
  end;
end;

function GetSystemProxyServer: string;
var
  Reg: TRegistry;
begin
  Result := '';
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly(INTERNET_SETTINGS_KEY) then
      try
        if Reg.ValueExists('ProxyServer') then
          Result := Reg.ReadString('ProxyServer');
      finally
        Reg.CloseKey;
      end;
  finally
    Reg.Free;
  end;
end;

function GetSystemProxyOverride: string;
var
  Reg: TRegistry;
begin
  Result := '';
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly(INTERNET_SETTINGS_KEY) then
      try
        if Reg.ValueExists('ProxyOverride') then
          Result := Reg.ReadString('ProxyOverride');
      finally
        Reg.CloseKey;
      end;
  finally
    Reg.Free;
  end;
end;

procedure OpenUrl(const AUrl: string);
begin
  ShellExecute(0, 'open', PChar(AUrl), nil, nil, SW_SHOWNORMAL);
end;

end.
