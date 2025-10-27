program Project1;

uses
  Vcl.Forms,
  Unit1 in 'Unit1.pas' {RedditViewer};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TRedditViewer, RedditViewer);
  Application.Run;
end.
