program _336_AutoSize;

{$MODE DELPHI}{$H+}
{$APPTYPE GUI}

uses
  Interfaces, Forms,
  _336_AutoSizeForm;
{$R *.res}

var
  Demo: TForm;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '336_autosize';
  Demo := CreateDemoForm(Application);
  Demo.Caption := 'Z UI 336  -  auto size and ellipsis';
  Demo.Show;
  Application.Run;
end.
