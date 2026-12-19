program TestShot;

{ 界面截图工具：运行主窗体，12 秒后把窗口保存为 PNG，便于人工检查界面 }
{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  Vcl.Forms,
  Vcl.Graphics,
  Vcl.ExtCtrls,
  Vcl.Imaging.pngimage,
  uMain in '..\src\uMain.pas' {frmMain},
  uTypes in '..\src\uTypes.pas',
  uConfig in '..\src\uConfig.pas',
  uDns in '..\src\uDns.pas',
  uResolver in '..\src\uResolver.pas',
  uHosts in '..\src\uHosts.pas',
  uSystem in '..\src\uSystem.pas',
  uProxy in '..\src\uProxy.pas';

type
  TShotter = class
  private
    FTimer: TTimer;
    FFile: string;
  public
    constructor Create(const AFile: string);
    procedure OnTimer(Sender: TObject);
  end;

constructor TShotter.Create(const AFile: string);
begin
  FFile := AFile;
  FTimer := TTimer.Create(nil);
  FTimer.Interval := 12000;
  FTimer.OnTimer := OnTimer;
end;

procedure TShotter.OnTimer(Sender: TObject);
var
  DC: HDC;
  R: TRect;
  Bmp: TBitmap;
  Png: TPngImage;
begin
  FTimer.Enabled := False;
  DC := GetWindowDC(frmMain.Handle);
  try
    GetWindowRect(frmMain.Handle, R);
    Bmp := TBitmap.Create;
    try
      Bmp.Width := R.Right - R.Left;
      Bmp.Height := R.Bottom - R.Top;
      BitBlt(Bmp.Canvas.Handle, 0, 0, Bmp.Width, Bmp.Height, DC, 0, 0, SRCCOPY);
      Png := TPngImage.Create;
      try
        Png.Assign(Bmp);
        Png.SaveToFile(FFile);
        Writeln('saved ', FFile, ' ', Bmp.Width, 'x', Bmp.Height);
      finally
        Png.Free;
      end;
    finally
      Bmp.Free;
    end;
  finally
    ReleaseDC(frmMain.Handle, DC);
  end;
  Application.Terminate;
end;

var
  Shotter: TShotter;

begin
  Application.Initialize;
  Application.CreateForm(TfrmMain, frmMain);
  Shotter := TShotter.Create(ExtractFilePath(ParamStr(0)) + 'shot.png');
  Application.Run;
  Shotter.Free;
end.
