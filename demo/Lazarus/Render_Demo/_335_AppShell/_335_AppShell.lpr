program _335_AppShell;

{$MODE DELPHI}{$H+}
{$APPTYPE GUI}

uses
  Interfaces, Forms,
  _335_AppShellForm;
{$R *.res}

var
  Demo: TForm;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '335_appshell';
  Demo := CreateDemoForm(Application);
  Demo.Caption := 'Z UI 335  -  application shell';
  Demo.Show;
  Application.Run;
end.
