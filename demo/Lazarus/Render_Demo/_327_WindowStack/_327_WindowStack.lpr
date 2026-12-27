program _327_WindowStack;

{$MODE DELPHI}{$H+}
{$APPTYPE GUI}

uses
  Interfaces, Forms,
  _327_WindowStackForm;
{$R *.res}

var
  Demo: TForm;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '327_windowstack';
  Demo := CreateDemoForm(Application);
  Demo.Caption := 'Z UI 327  -  windows';
  Demo.Show;
  Application.Run;
end.
