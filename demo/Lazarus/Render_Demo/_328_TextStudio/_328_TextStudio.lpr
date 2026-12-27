program _328_TextStudio;

{$MODE DELPHI}{$H+}
{$APPTYPE GUI}

uses
  Interfaces, Forms,
  _328_TextStudioForm;
{$R *.res}

var
  Demo: TForm;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '328_textstudio';
  Demo := CreateDemoForm(Application);
  Demo.Caption := 'Z UI 328  -  typography';
  Demo.Show;
  Application.Run;
end.
