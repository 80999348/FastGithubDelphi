program TestHosts;

{ hosts 管理自测：使用临时文件，不修改系统 hosts }
{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  uTypes,
  uConfig,
  uHosts;

var
  TmpFile: string;
  C: TFastGithubConfig;
  Entries: THostsEntries;
  Err: string;
  Lines: TStringList;
  Count: Integer;

procedure DumpFile(const ATitle: string);
var
  L: TStringList;
  i: Integer;
begin
  Writeln('--- ', ATitle, ' ---');
  L := TStringList.Create;
  try
    L.LoadFromFile(TmpFile, TEncoding.ANSI);
    for i := 0 to L.Count - 1 do
      Writeln('  | ', L[i]);
  finally
    L.Free;
  end;
end;

begin
  TmpFile := ExtractFilePath(ParamStr(0)) + 'hosts.test';
  HostsPathOverride := TmpFile;

  // 准备一个"已有冲突记录"的 hosts
  Lines := TStringList.Create;
  try
    Lines.Add('# 模拟 hosts');
    Lines.Add('127.0.0.1 localhost');
    Lines.Add('1.2.3.4 github.com');
    Lines.Add('9.9.9.9 example.com');
    Lines.SaveToFile(TmpFile, TEncoding.ANSI);
  finally
    Lines.Free;
  end;

  if FileExists(HostsBackupPath) then
    DeleteFile(HostsBackupPath);

  C := TFastGithubConfig.Create(ExtractFilePath(ParamStr(0)) + 'test.ini');
  C.Load;
  try
    Writeln('配置文件：', C.FileName);
    Writeln('github.com 是否加速域名：', C.IsProxyDomain('github.com'));
    Writeln('raw.githubusercontent.com：', C.IsProxyDomain('raw.githubusercontent.com'));
    Writeln('a.b.github.com（通配不跨点）：', C.IsProxyDomain('a.b.github.com'));
    Writeln('example.com：', C.IsProxyDomain('example.com'));

    Writeln('注释冲突行：', CommentConflicts(C, Count), ' 行数=', Count);
    DumpFile('注释冲突后');

    SetLength(Entries, 3);
    Entries[0].Domain := 'github.com';      Entries[0].IP := '20.205.243.166';
    Entries[1].Domain := 'api.github.com';  Entries[1].IP := '20.205.243.168';
    Entries[2].Domain := 'raw.githubusercontent.com'; Entries[2].IP := '185.199.108.133';

    Writeln('写入 hosts：', ApplyHosts(Entries, Err), ' ', Err);
    DumpFile('写入后');

    Writeln('再次写入（应替换旧区块而不是重复追加）：');
    Writeln('  结果：', ApplyHosts(Entries, Err), ' ', Err);
    DumpFile('第二次写入后');

    Writeln('恢复 hosts：', RestoreHosts(Err), ' ', Err);
    DumpFile('恢复后');
    Writeln('备份是否已删除：', not HasHostsBackup);
  finally
    C.Free;
    DeleteFile(TmpFile);
  end;

  Writeln('done.');
end.
