program _334_FlyIn;

{$MODE DELPHI}{$H+}
{$APPTYPE GUI}

uses
  Interfaces, Forms, SysUtils,
  _334_FlyInForm;
{$R *.res}

var
  Demo: TForm;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '334_flyin';
  try
    Demo := CreateDemoForm(Application);
    Demo.Caption := 'Z UI 334  -  fly in, fly out';
    Demo.Show;
    Application.Run;
  except
    on E: Exception do
      begin
        WriteLn('EXCEPTION ', E.ClassName, ': ', E.Message);
        Flush(Output);
      end;
  end;
end.
