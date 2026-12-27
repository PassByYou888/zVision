program _330_MenuLab;

{$MODE DELPHI}{$H+}
{$APPTYPE GUI}

uses
  Interfaces, Forms,
  _330_MenuLabForm;
{$R *.res}

var
  Demo: TForm;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '330_menulab';
  Demo := CreateDemoForm(Application);
  Demo.Caption := 'Z UI 330  -  menus';
  Demo.Show;
  Application.Run;
end.
