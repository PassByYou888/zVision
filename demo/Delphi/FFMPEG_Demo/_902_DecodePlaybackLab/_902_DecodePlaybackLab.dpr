program _902_DecodePlaybackLab;

{
  DECODE PLAYBACK LAB  (demo 902)
  ===============================

  WHAT THIS DEMO DOES
  -------------------
  Encodes the same 60 deterministic frames through four H.264 lanes, decodes
  every stream back with libavcodec, keeps all 60 decoded pictures per lane and
  plays them: play/pause, frame step, scrub, split view with a draggable
  divider, blink comparison, difference map and an error map against the source.

    lane 0  libx264      GOP 12, P frames            constant QP 26
    lane 1  h264 (Pascal)      key interval 12             constant QP 26
    lane 2  libx264      key interval 1, all intra   constant QP 26
    lane 3  h264 (Pascal)      key interval 1              constant QP 26

  WHERE THE NUMBERS COME FROM
  ---------------------------
  Every PSNR is measured on the decoder's own yuv420p planes, before the colour
  conversion ReadFrame performs for display, against the single 4:2:0
  conversion of the source that the Pascal encoder also consumes.  The page
  reports one number per frame, so the quality track is a measurement of the
  stream and not a decoration.

  WHY FOUR LANES AND NOT SIX
  --------------------------
  Six lanes of decoded frames would be 110 MB of rasters for a page that can
  show two at a time.  Two structures times two encoders is the smallest set
  that answers the question this lab is about: does the predicted stream look
  different at the same quantiser, and where.

  AUTOMATION
  ----------
  --auto               render the page unattended and halt
  --frames N           how many capture frames to write
  --ui-shot            one still of the page, as <exe>_screen.png
  --ui-log             write <exe>_ui.log with the page's own event trace

  Every file this executable reads or writes lives in the folder it was started
  from and starts with its own name:

    <exe>_screen.png     the page as a still
    <exe>_frame_NN.png   capture frames
    <exe>_run.log        what the session did, written when it ends
    <exe>_ui.log         pointer and key trace
    <exe>_<lane>.es      the four elementary streams the lab encoded

  Live playback needs a human, so the live window starts nothing until RUN; the
  unattended path renders the page it was given and reports what the lanes
  measured.
}

{$R *.res}

uses
  System.SysUtils,
  System.StartUpCopy,
  FMX.Forms,
  _902_MotionDemo.Host,
  _902_DecodePlaybackLabFrm in '_902_DecodePlaybackLabFrm.pas' {_902_DecodePlaybackLabForm};

{ No start-up trace file lives here: the host writes <exe>_run.log and that is
  the one account of a session. }

begin
  Application.Initialize;
  Application.CreateForm(T_902_DecodePlaybackLabForm, _902_DecodePlaybackLabForm);
  { Automation must never depend on a human closing the window. }
  if HasAutomationArg then
    begin
      if not Application.IsRealCreateFormsCalled then
          Application.RealCreateForms;
      if _902_DecodePlaybackLabForm.RunAutomation then
          Halt(_902_DecodePlaybackLabForm.ExitCode);
    end;
  Application.Run;
  Halt(_902_DecodePlaybackLabForm.ExitCode);
end.
