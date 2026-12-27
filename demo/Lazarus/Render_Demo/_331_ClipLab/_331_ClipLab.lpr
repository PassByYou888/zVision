program _331_ClipLab;

{$MODE DELPHI}{$H+}
{$APPTYPE GUI}

uses
  Interfaces, Forms,
  _331_ClipLabForm;
{$R *.res}

var
  Demo: TForm;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '331_cliplab';
  Demo := CreateDemoForm(Application);
  Demo.Caption := 'Z UI 331  -  clip stack';
  Demo.Show;
  Application.Run;
end.
