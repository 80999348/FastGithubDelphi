object frmMain: TfrmMain
  Left = 0
  Top = 0
  Caption = 'FastGithub Delphi 版 - GitHub 加速'
  ClientHeight = 620
  ClientWidth = 900
  Color = clBtnFace
  Constraints.MinHeight = 500
  Constraints.MinWidth = 820
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -14
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  OnCloseQuery = FormCloseQuery
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 19
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 900
    Height = 132
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 10
      Width = 320
      Height = 25
      Caption = 'FastGithub Delphi 版'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -19
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblStatus: TLabel
      Left = 18
      Top = 42
      Width = 110
      Height = 19
      Caption = '状态：未启动'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGray
      Font.Height = -14
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object lblProxy: TLabel
      Left = 18
      Top = 66
      Width = 420
      Height = 19
      Caption = '本地代理：http://127.0.0.1:38457（未启动）'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6710886
      Font.Height = -14
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object btnStart: TButton
      Left = 18
      Top = 94
      Width = 100
      Height = 30
      Caption = '开始加速'
      TabOrder = 0
      OnClick = btnStartClick
    end
    object btnStop: TButton
      Left = 128
      Top = 94
      Width = 100
      Height = 30
      Caption = '停止'
      TabOrder = 1
      OnClick = btnStopClick
    end
    object btnTest: TButton
      Left = 238
      Top = 94
      Width = 100
      Height = 30
      Caption = '重新测速'
      TabOrder = 2
      OnClick = btnTestClick
    end
    object btnHosts: TButton
      Left = 348
      Top = 94
      Width = 100
      Height = 30
      Caption = '写入 Hosts'
      TabOrder = 3
      OnClick = btnHostsClick
    end
    object btnRestore: TButton
      Left = 458
      Top = 94
      Width = 100
      Height = 30
      Caption = '恢复 Hosts'
      TabOrder = 4
      OnClick = btnRestoreClick
    end
    object btnSysProxy: TButton
      Left = 568
      Top = 94
      Width = 100
      Height = 30
      Caption = '系统代理'
      TabOrder = 5
      OnClick = btnSysProxyClick
    end
    object btnConfig: TButton
      Left = 678
      Top = 94
      Width = 100
      Height = 30
      Caption = '打开配置'
      TabOrder = 6
      OnClick = btnConfigClick
    end
  end
  object StatusBar: TStatusBar
    Left = 0
    Top = 601
    Width = 900
    Height = 19
    Panels = <
      item
        Width = 200
      end
      item
        Width = 200
      end
      item
        Width = 50
      end>
    SimplePanel = False
  end
  object memLog: TMemo
    Left = 0
    Top = 451
    Width = 900
    Height = 150
    Align = alBottom
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -12
    Font.Name = 'Consolas'
    Font.Style = []
    ParentFont = False
    ReadOnly = True
    ScrollBars = ssBoth
    TabOrder = 2
    WordWrap = False
  end
  object lvDomains: TListView
    Left = 0
    Top = 132
    Width = 900
    Height = 319
    Align = alClient
    Columns = <
      item
        Caption = '域名'
        Width = 280
      end
      item
        Caption = '最快 IP'
        Width = 150
      end
      item
        Caption = '时延(ms)'
        Width = 80
      end
      item
        Caption = '全部候选 IP'
        Width = 300
      end>
    GridLines = True
    ReadOnly = True
    RowSelect = True
    TabOrder = 3
    ViewStyle = vsReport
  end
  object TrayIcon: TTrayIcon
    PopupMenu = PopupMenu
    Visible = False
    OnDblClick = TrayIconDblClick
    Left = 840
    Top = 24
  end
  object PopupMenu: TPopupMenu
    Left = 840
    Top = 64
    object miShow: TMenuItem
      Caption = '显示主界面'
      Default = True
      OnClick = miShowClick
    end
    object miExit: TMenuItem
      Caption = '退出'
      OnClick = miExitClick
    end
  end
end
