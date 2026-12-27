program _332_ItemList;

{$MODE DELPHI}{$H+}
{$APPTYPE GUI}

uses
  Interfaces, Forms,
  _332_ItemListForm;
{$R *.res}

var
  Demo: TForm;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '332_itemlist';
  Demo := CreateDemoForm(Application);
  Demo.Caption := 'Z UI 332  -  item list and picture';
  Demo.Show;
  Application.Run;
end.
