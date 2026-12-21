program _900_FFmpegVsPascalCodec;

{
  CODEC COMPARE LAB  (demo 900)
  =============================

  WHAT THIS DEMO DOES
  ------------------
  Six encoders, one source, and every number on the page produced from a real
  decode: 60 deterministic 320 x 240 frames go through libx264, libx265 and the
  two pure Pascal encoders, h264 (Pascal) and h265 (Pascal), the streams are written to
  disk, decoded back by libavcodec, and compared plane by plane in the yuv420p
  domain.

    lane 0  libx264      GOP 12, P frames            constant QP
    lane 1  h264 (Pascal)      key interval 12             constant QP
    lane 2  libx264      key interval 1, all intra   constant QP
    lane 3  h264 (Pascal)      key interval 1              constant QP
    lane 4  libx265      key interval 1, all intra   constant QP
    lane 5  h265 (Pascal)      IDR only by design          constant QP

  WHY THE PAIRS
  -------------
  The Pascal H.265 encoder codes IDR pictures only.  Measuring it against an
  encoder that emits P frames would compare picture structure, not coding
  efficiency, so every pair here is structure matched: IPPP against IPPP and
  all-intra against all-intra.  The H.264 column and the H.265 column are
  printed side by side for information only; a QP index does not denote the
  same quantiser step in the two standards, and the page says so.

  WHY PSNR IS MEASURED IN THE YUV DOMAIN
  --------------------------------------
  TFFMPEG_Reader.Decoded_Frame exposes the decoder's own yuv420p output, before
  the sws_scale to BGRA that ReadFrame performs for display.  Comparing on the
  BGRA raster would add a YUV -> RGB -> YUV round trip and report that error as
  codec error.  The source planes are produced once, by the same conversion
  both Pascal encoders consume, so those two lanes see bit identical input.

  WHAT THE PAGE IS ALLOWED TO CLAIM
  ---------------------------------
  Bytes, encode milliseconds and frame counts are facts.  PSNR at one QP is a
  measurement of a particular operating point, not a ranking of the encoders:
  the page prints the numbers and the ratios, and the status log carries the
  checks (frame counts, chroma plane order, H.265 reconstruction against its
  own bitstream) that have to pass before any of it may be read.

  AUTOMATION
  ----------
  --auto               run the whole experiment and halt
  --frames N           how many capture frames to write (the experiment is
                       constant, the phase of the page is not)
  --ui-shot            one still of the page, as <exe>_screen.png
  --p0 .. --p2         live parameters, when a scene exposes them

  The page builds itself on the first paint and therefore never needs a human:
  the automation path renders into an offscreen 1600 x 900 bitmap and halts.

  PATHS
  -----
  No absolute path appears in this file or in the .dproj.  Every file this
  executable writes goes into the folder it was started from, and every name
  starts with the executable's own name:

    <exe>_run.log          what the session did, written when it ends
    <exe>_screen.png       the page as a still (--ui-shot)
    <exe>_frame_NN.png     capture frames (--auto --frames N)
    <exe>_ui.log           pointer and key trace (--ui-log)
    <exe>_stream_<lane>.es the elementary streams the encoders produced

  The FFmpeg DLLs are loaded from that same folder, so the built folder can be
  copied anywhere on its own.
}

{$R *.res}

uses
  System.SysUtils,
  System.StartUpCopy,
  FMX.Forms,
  _900_MotionDemo.Host,
  _900_FFmpegVsPascalCodecFrm in '_900_FFmpegVsPascalCodecFrm.pas' {_900_FFmpegVsPascalCodecForm};

{ No start-up trace file lives here: the host writes <exe>_run.log and that is
  the one account of a session.  A second, half written log next to it would
  only raise the question of which one is true. }

begin
  Application.Initialize;
  Application.CreateForm(T_900_FFmpegVsPascalCodecForm, _900_FFmpegVsPascalCodecForm);
  { Automation must never depend on a human closing the window. }
  if HasAutomationArg then
    begin
      if not Application.IsRealCreateFormsCalled then
          Application.RealCreateForms;
      if _900_FFmpegVsPascalCodecForm.RunAutomation then
          Halt(_900_FFmpegVsPascalCodecForm.ExitCode);
    end;
  Application.Run;
  Halt(_900_FFmpegVsPascalCodecForm.ExitCode);
end.
