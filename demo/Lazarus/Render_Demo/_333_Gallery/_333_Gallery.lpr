program _333_Gallery;

{$MODE DELPHI}{$H+}
{$APPTYPE GUI}

uses
  Interfaces, Forms,
  _333_GalleryForm;
{$R *.res}

var
  Demo: TForm;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '333_gallery';
  Demo := CreateDemoForm(Application);
  Demo.Caption := 'Z UI 333  -  picture and gallery';
  Demo.Show;
  Application.Run;
end.
