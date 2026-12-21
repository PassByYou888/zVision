program _901_VclRenderEncodeLab;

{
  A VCL program that renders its own picture, encodes it with two independent
  codec families, writes real files, decodes them back and measures the
  difference.

  The form is the whole program.  Started with arguments it runs the lab once
  on show, writes <exe>_screen.png and <exe>_run.log into the folder the
  executable sits in, and exits with the number of failed checks.  Started with
  no argument it opens the same lab as a window.  Both paths measure the same
  thing, so a run that passes unattended is a run that would also pass by hand.

  No absolute path appears here or in the .dproj, and no file is read from or
  written to anywhere but that folder: the built folder can be copied anywhere.

  SWITCHES
    -w N -h N -frames N -fps N -qp N -gop N   the picture and its encoding
    -sweep 16,20,24,26                       the QP list of the rate curve
    -nosweep                                 single pass, no curve
    -uishot=<file>                           paint the page to a png and exit
    -ui                                      force the interactive window
}

uses
  Vcl.Forms,
  _901_VclRenderEncodeFrm in '_901_VclRenderEncodeFrm.pas' {VclRenderEncodeForm},
  _901_VclRenderEncode.Lanes in '_901_VclRenderEncode.Lanes.pas';

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TVclRenderEncodeForm, VclRenderEncodeForm);
  Application.Run;
end.
