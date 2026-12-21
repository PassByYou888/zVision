program _903_SeekIndexLab;

{
  A random access certification bench: it decodes a file in order to build the
  truth table, then seeks to every frame by that frame's own timestamp and
  checks that the picture it gets back is the picture the sequential pass saw.

  The form is the whole program. It runs the lab once on show, draws the page,
  writes <exe>_screen.png and <exe>_run.log into the folder the executable sits in, and exits with the
  number of failed checks.  Started with no argument it opens the same page as a window.  There is no second code path, so
  a run that passes unattended is a run that also passes by hand.
}

uses
  Vcl.Forms,
  _903_SeekIndexFrm in '_903_SeekIndexFrm.pas' {SeekIndexForm},
  _903_SeekIndex.Engine in '_903_SeekIndex.Engine.pas';

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TSeekIndexForm, SeekIndexForm);
  Application.Run;
end.
