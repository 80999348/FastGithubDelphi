unit uTypes;

{ 公共类型与常量，对应原项目 FastGithub.DomainResolve 中的各种 record }

interface

uses
  System.SysUtils;

type
  /// <summary>日志回调（对应 Serilog 的 ILogger 输出）</summary>
  TLogProc = reference to procedure(const AMessage: string);

  /// <summary>一次解析得到的 IP 及其实测连接时延</summary>
  TResolvedIP = record
    IP: string;
    /// <summary>毫秒，LATENCY_UNREACHABLE 表示不可连接</summary>
    LatencyMs: Integer;
  end;
  TResolvedIPs = TArray<TResolvedIP>;

  /// <summary>DNS 查询结果（对应 C# 的 LookupResult）</summary>
  TDnsResult = record
    Success: Boolean;
    Addresses: TArray<string>;
    /// <summary>秒</summary>
    TimeToLive: Integer;
  end;

const
  /// <summary>连接失败标记</summary>
  LATENCY_UNREACHABLE = -1;

  /// <summary>DNS 最小 TTL（对应 minTimeToLive = 30s）</summary>
  DNS_MIN_TTL = 30;

  /// <summary>DNS 最大 TTL（对应 maxTimeToLive = 10min）</summary>
  DNS_MAX_TTL = 600;

  /// <summary>只保留前 N 个 IP（对应 MAX_IP_COUNT = 3）</summary>
  MAX_IP_COUNT = 3;

  /// <summary>连接测速超时（对应 connectTimeout = 5s）</summary>
  CONNECT_TIMEOUT_MS = 2000;

  /// <summary>单次 DNS 解析超时（对应 resolveTimeout，取 2.5s 以适应国内网络）</summary>
  DNS_TIMEOUT_MS = 2500;

  /// <summary>写入 hosts 的区块标记</summary>
  HOSTS_BEGIN_MARK = '# ==== FastGithub Begin (auto generated) ====';
  HOSTS_END_MARK   = '# ==== FastGithub End ====';

/// <summary>空日志实现</summary>
procedure NopLog(const AMessage: string);

implementation

procedure NopLog(const AMessage: string);
begin
  // 什么都不做
end;

end.
