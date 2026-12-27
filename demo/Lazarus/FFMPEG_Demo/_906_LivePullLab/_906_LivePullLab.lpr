program _906_LivePullLab;

{
  906  live pull  -  Lazarus / FPC edition
  =======================================

  Receives an RTSP or RTMP stream with X:\ffmpeg\Z.FFMPEG.Reader.pas, shows the
  decoded picture and reports what the receiver itself measured: real frame
  rate, decode time, reconnects, codec and the last error.

  WHY THIS DEMO EXISTS
  --------------------
  905 pushes into a server and proves the publisher half of the pair.  A
  publisher that nobody watches proves nothing about the wire, so this demo is
  the other end of the same cable: point it at the address 905 is publishing to
  and the picture on screen is what a viewer really receives.  It also covers
  what a file player never has to: the link is cut on purpose and the receiver
  has to notice, reconnect and come back without the user touching anything.

  The window is built by the designer (.lfm) and the form unit only drives it,
  so the layout stays something a person can move around in the IDE.

  Run with no argument to see the window; pass -auto:<seconds> to run it
  unattended, which writes <exe>_frame.png and <exe>_run.log next to the exe.
}

{$MODE DELPHI}{$H+}

uses
  Interfaces, Forms, LCLType,
  _906_LivePullForm;
{$R *.res}

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '906  live pull';
  { CreateForm streams the designed .lfm.  Application.Initialize has to have
    run first, otherwise the widgetset has no window class yet and streaming
    fails with "window class not found". }
  Application.CreateForm(TLivePullForm, LivePullForm);
  Application.Run;
  Halt(LivePullForm.Exit_Code);
end.