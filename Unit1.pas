unit Unit1;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants, System.Classes,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls,
  Vcl.ComCtrls, System.JSON, System.Generics.Collections;

type

  // One post (row in the ListView)
  TPostItem = record
    Title: string;
    Author: string;
    Score: Integer;
    NumComments: Integer;
    CreatedUTC: TDateTime;
    Permalink: string;
    SelfText: string;
    UpvoteRatio: Double;
  end;

  // Attached to each TreeView node so we can show full comment text
  TCommentInfo = class
  public
    Author: string;
    Body: string;
    Score: Integer;
    CreatedDT: TDateTime;
  end;

  TPostStats = record
    Count: Integer;
    TotalScore: Integer;
    TotalComments: Integer;
    AvgScore: Double;
    AvgComments: Double;
    TopTitle: string;
    TopScore: Integer;
  end;

  // ====== Main form components and event handlers ======

  TRedditViewer = class(TForm)
    EditSubreddit: TEdit;
    BtnLoad: TButton;
    LvPosts: TListView;
    MemoPost: TMemo;
    TvComments: TTreeView;
    MemoComment: TMemo;
    StatusBar: TStatusBar;
    BtnAnalyze: TButton;
    LblSentiment: TLabel;
    procedure BtnLoadClick(Sender: TObject);
    procedure EditSubredditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure LvPostsSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure BtnAnalyzeClick(Sender: TObject);
  private
    FPosts: TList<TPostItem>;
    FStatusBase: string; // // Base status bar text for post statistics
    FLastSentimentText: string;   // Last sentiment analysis result shown in status bar

    // helpers
    function HttpGetJson(const AUrl: string): string;
    function JsonQuote(const S: string): string;
    class function UnixToLocalDateTime(const UnixSeconds: Int64): TDateTime; static;
    class function GetStr(const Obj: TJSONObject; const Name: string; const Default: string = ''): string; static;
    class function GetInt(const Obj: TJSONObject; const Name: string; const Default: Integer = 0): Integer; static;
    class function GetDbl(const Obj: TJSONObject; const Name: string; const Default: Double = 0): Double; static;

    // posts
    procedure LoadPosts(const ASubreddit: string);
    procedure FillPostsList(const JsonText: string);
    procedure ShowPostDetails(const Post: TPostItem);

    // comments
    procedure LoadAndShowComments(const Permalink: string);
    procedure FillCommentsTree(const JsonText: string);
    procedure AddCommentNodeRecursive(const ParentNode: TTreeNode; const CommentObj: TJSONObject);

    // comment selection rendering + memory cleanup
    procedure ShowSelectedComment;
    procedure TvCommentsChange(Sender: TObject; Node: TTreeNode);
    procedure TvCommentsClick(Sender: TObject);
    procedure TvCommentsDeletion(Sender: TObject; Node: TTreeNode);

    // stats
    function CalcPostStats: TPostStats;
    procedure ShowPostStats(const S: TPostStats);
    procedure ShowCommentStats; // comment count for current post
    procedure UpdateStatusBar;    // recomposes the full status bar text

    // ai analysis
    function PostJsonToWorker(const Url, Payload: string): string;
    function AnalyzeSentimentViaProxy(const Text: string): string;
    procedure ShowSentimentBadge(const Sent: string);
  public
    procedure AfterConstruction; override;
    procedure BeforeDestruction; override;
  end;

var
  RedditViewer: TRedditViewer;

implementation

{$R *.dfm}

uses
  System.NetEncoding, System.StrUtils, System.Net.HttpClient,
  System.Net.URLClient, System.DateUtils, System.Threading;

const
  WORKER_URL        = 'https://openai-proxy.elias-c2c.workers.dev/analyze';
  SENT_MODEL        = 'gpt-4o-mini';        // AI model for sentiment analysis
  SENT_TEMPERATURE  = 0.2;                  // 0.0–2.0
  //SENT_EFFORT       = 'low';                // 'low' | 'medium' | 'high' (ignored by non-reasoning models)

{====================== GENERAL HELPERS ======================}

class function TRedditViewer.UnixToLocalDateTime(const UnixSeconds: Int64): TDateTime;
begin
  Result := IncSecond(EncodeDate(1970,1,1), UnixSeconds);
  Result := TTimeZone.Local.ToLocalTime(Result);
end;

class function TRedditViewer.GetStr(const Obj: TJSONObject; const Name: string; const Default: string): string;
var V: TJSONValue;
begin
  V := Obj.Values[Name];
  if Assigned(V) then
    Result := V.Value
  else
    Result := Default;
end;

class function TRedditViewer.GetInt(const Obj: TJSONObject; const Name: string; const Default: Integer): Integer;
var V: TJSONValue;
    N: Double;
begin
  V := Obj.Values[Name];
  if Assigned(V) and TryStrToFloat(V.Value, N, TFormatSettings.Invariant) then
    Result := Trunc(N)
  else
    Result := Default;
end;

class function TRedditViewer.GetDbl(const Obj: TJSONObject; const Name: string; const Default: Double): Double;
var V: TJSONValue;
    N: Double;
begin
  V := Obj.Values[Name];
  if Assigned(V) and TryStrToFloat(V.Value, N, TFormatSettings.Invariant) then
    Result := N
  else
    Result := Default;
end;

function TRedditViewer.HttpGetJson(const AUrl: string): string;
var
  Client: THTTPClient;
  Resp: IHTTPResponse;
begin
  Client := THTTPClient.Create;
  try
    Client.UserAgent := 'DelphiRedditViewer/1.0 (by u/example_user)';
    Client.Accept := 'application/json';
    {$IF declared(THTTPSecureProtocol)}
    Client.SecureProtocols := [THTTPSecureProtocol.TLS12];
    {$IFEND}

    Resp := Client.Get(AUrl);
    if Resp.StatusCode <> 200 then
      raise Exception.CreateFmt('HTTP %d: %s', [Resp.StatusCode, Resp.StatusText]);

    Result := Resp.ContentAsString(TEncoding.UTF8);
  finally
    Client.Free;
  end;
end;

function TRedditViewer.JsonQuote(const S: string): string;
var
  i: Integer;
  ch: Char;
  sb: TStringBuilder;
begin
  sb := TStringBuilder.Create(Length(S) + 16);
  try
    sb.Append('"');
    for i := 1 to Length(S) do
    begin
      ch := S[i];
      case ch of
        '"':  sb.Append('\"');
        '\':  sb.Append('\\');
        #8:   sb.Append('\b');
        #9:   sb.Append('\t');
        #10:  sb.Append('\n');
        #12:  sb.Append('\f');
        #13:  sb.Append('\r');
      else
        if Ord(ch) < 32 then
          sb.Append(Format('\u%.4x', [Ord(ch)]))  // other control chars
        else
          sb.Append(ch);
      end;
    end;
    sb.Append('"');
    Result := sb.ToString;
  finally
    sb.Free;
  end;
end;

{====================== STATS HELPERS ======================}

function TRedditViewer.CalcPostStats: TPostStats;
var
  i: Integer;
  P: TPostItem;
begin
  Result.Count := FPosts.Count;
  Result.TotalScore := 0;
  Result.TotalComments := 0;
  Result.TopScore := Low(Integer);
  Result.TopTitle := '';

  for i := 0 to FPosts.Count - 1 do
  begin
    P := FPosts[i];
    Inc(Result.TotalScore, P.Score);
    Inc(Result.TotalComments, P.NumComments);
    if P.Score > Result.TopScore then
    begin
      Result.TopScore := P.Score;
      Result.TopTitle := P.Title;
    end;
  end;

  if Result.Count > 0 then
  begin
    Result.AvgScore := Result.TotalScore / Result.Count;
    Result.AvgComments := Result.TotalComments / Result.Count;
  end
  else
  begin
    Result.AvgScore := 0;
    Result.AvgComments := 0;
  end;
end;

procedure TRedditViewer.ShowPostStats(const S: TPostStats);
begin
  FStatusBase := Format(
    'Posts: %d  | Avg score: %.1f  | Avg comments: %.1f  | Top: %s (%d)',
    [S.Count, S.AvgScore, S.AvgComments,
     Copy(S.TopTitle, 1, 40) + IfThen(Length(S.TopTitle) > 40, '…', ''), S.TopScore]
  );
  StatusBar.SimpleText := FStatusBase;
end;

procedure TRedditViewer.ShowCommentStats;
begin
  StatusBar.SimpleText := Format('%s  | Comments shown: %d',
    [FStatusBase, TvComments.Items.Count]);
end;

procedure TRedditViewer.UpdateStatusBar;
var
  S: string;
begin
  // base + comments
  S := FStatusBase;
  if TvComments.Items.Count > 0 then
    S := Format('%s  | Comments shown: %d', [S, TvComments.Items.Count]);

  // append sentiment (if any)
  if FLastSentimentText <> '' then
    S := S + '  | ' + FLastSentimentText;

  StatusBar.SimpleText := S;
end;

{====================== LIFECYCLE ============================}

procedure TRedditViewer.AfterConstruction;
begin
  inherited;
  FPosts := TList<TPostItem>.Create;

  // UI defaults...
  LvPosts.ViewStyle := vsReport;
  if LvPosts.Columns.Count = 0 then
  begin
    with LvPosts.Columns.Add do begin Caption := 'Title'; Width := 500; end;
    with LvPosts.Columns.Add do begin Caption := 'Author'; Width := 120; end;
    with LvPosts.Columns.Add do begin Caption := 'Score'; Width := 70; end;
    with LvPosts.Columns.Add do begin Caption := 'Comments'; Width := 90; end;
    with LvPosts.Columns.Add do begin Caption := 'Created'; Width := 150; end;
  end;

  MemoPost.ReadOnly := True;  MemoPost.ScrollBars := ssVertical;
  MemoComment.ReadOnly := True; MemoComment.WordWrap := True; MemoComment.ScrollBars := ssVertical;

  EditSubreddit.Text := 'delphi';
  EditSubreddit.OnKeyDown := EditSubredditKeyDown;

  BtnLoad.OnClick := BtnLoadClick;
  LvPosts.OnSelectItem := LvPostsSelectItem;

  // Auto-load comments when a post is selected
  TvComments.OnChange := TvCommentsChange;
  TvComments.OnClick := TvCommentsClick;
  TvComments.OnDeletion := TvCommentsDeletion; // free Node.Data
  BtnAnalyze.OnClick := BtnAnalyzeClick;

  // (Optional) make selection visible even when control loses focus
  TvComments.HideSelection := False;
end;


procedure TRedditViewer.BeforeDestruction;
begin
  // Clearing the tree triggers OnDeletion, which frees TCommentInfo nodes
  TvComments.Items.Clear;
  FPosts.Free;
  inherited;
end;

{====================== POSTS ================================}

procedure TRedditViewer.BtnLoadClick(Sender: TObject);
begin
  LoadPosts(Trim(EditSubreddit.Text));
end;

procedure TRedditViewer.EditSubredditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    Key := 0; // stop the default beep sound
    BtnLoad.Click; // act as if Load button was clicked
  end;
end;

procedure TRedditViewer.LoadPosts(const ASubreddit: string);
var
  Url: string;
begin
  if ASubreddit = '' then
    raise Exception.Create('Please enter a subreddit.');

  LvPosts.Items.BeginUpdate;
  TvComments.Items.BeginUpdate;
  try
    LvPosts.Items.Clear;
    TvComments.Items.Clear;
    MemoPost.Clear;
    MemoComment.Clear;
  finally
    LvPosts.Items.EndUpdate;
    TvComments.Items.EndUpdate;
  end;

  Url := Format('https://www.reddit.com/r/%s/.json?limit=50&raw_json=1', [ASubreddit]);

  TTask.Run(
    procedure
    var JsonText: string;
    begin
      try
        JsonText := HttpGetJson(Url);
        TThread.Queue(nil,
          procedure
          begin
            FillPostsList(JsonText);
          end);
      except
        on E: Exception do
          TThread.Queue(nil,
            procedure
            begin
              Application.MessageBox(PChar('Failed to load posts: ' + E.Message), 'Error', MB_ICONERROR);
            end);
      end;
    end);
end;

procedure TRedditViewer.FillPostsList(const JsonText: string);
var
  Root, DataObj, ChildObj, PostObj: TJSONObject;
  VChildren, VChild: TJSONValue;
  ArrChildren: TJSONArray;
  I: Integer;
  Item: TListItem;
  P: TPostItem;
begin
  FPosts.Clear;
  LvPosts.Items.BeginUpdate;
  try
    Root := TJSONObject(TJSONObject.ParseJSONValue(JsonText));
    try
      if not Assigned(Root) then
        raise Exception.Create('Invalid JSON (posts).');

      DataObj := Root.Values['data'] as TJSONObject;
      if not Assigned(DataObj) then Exit;

      VChildren := DataObj.Values['children'];
      if not Assigned(VChildren) then Exit;

      ArrChildren := VChildren as TJSONArray;
      for I := 0 to ArrChildren.Count - 1 do
      begin
        ChildObj := (ArrChildren.Items[I] as TJSONObject);
        PostObj := ChildObj.Values['data'] as TJSONObject;
        if not Assigned(PostObj) then Continue;

        P.Title        := GetStr(PostObj, 'title');
        P.Author       := GetStr(PostObj, 'author');
        P.Score        := GetInt(PostObj, 'score');
        P.NumComments  := GetInt(PostObj, 'num_comments');
        P.CreatedUTC   := UnixToLocalDateTime(GetInt(PostObj, 'created_utc'));
        P.Permalink    := GetStr(PostObj, 'permalink');
        P.SelfText     := GetStr(PostObj, 'selftext');
        P.UpvoteRatio  := GetDbl(PostObj, 'upvote_ratio');

        FPosts.Add(P);

        Item := LvPosts.Items.Add;
        Item.Caption := P.Title;
        Item.SubItems.Add(P.Author);
        Item.SubItems.Add(P.Score.ToString);
        Item.SubItems.Add(P.NumComments.ToString);
        Item.SubItems.Add(FormatDateTime('yyyy-mm-dd hh:nn', P.CreatedUTC));
        Item.Data := Pointer(NativeInt(FPosts.Count - 1)); // Store post index for quick lookup when selected
      end;
    finally
      Root.Free;
    end;
  finally
    LvPosts.Items.EndUpdate;
  end;
  var PS := CalcPostStats;
  FStatusBase := Format(
    'Posts: %d  | Avg score: %.1f  | Avg comments: %.1f  | Top: %s (%d)',
    [PS.Count, PS.AvgScore, PS.AvgComments,
     Copy(PS.TopTitle, 1, 40) + IfThen(Length(PS.TopTitle) > 40, '…', ''), PS.TopScore]
  );
  // reset sentiment whenever we reload posts
  FLastSentimentText := '';
  UpdateStatusBar;
end;

procedure TRedditViewer.LvPostsSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
var
  Index: Integer;
  Post: TPostItem;
begin
  if not Selected then Exit;

  // reset sentiment for the newly selected post
  FLastSentimentText := '';
  {$IF DECLARED(LblSentiment)}
  LblSentiment.Caption := 'Sentiment?';
  LblSentiment.Font.Color := clWindowText;
  {$IFEND}
  UpdateStatusBar;

  Index := NativeInt(Item.Data);
  if (Index < 0) or (Index >= FPosts.Count) then Exit;

  Post := FPosts[Index];
  ShowPostDetails(Post);
  LoadAndShowComments(Post.Permalink);
end;


procedure TRedditViewer.ShowPostDetails(const Post: TPostItem);
begin
  MemoPost.Lines.BeginUpdate;
  try
    MemoPost.Clear;
    MemoPost.Lines.Add('[Title]');
    MemoPost.Lines.Add(Post.Title);
    MemoPost.Lines.Add('');
    MemoPost.Lines.Add('[Author] ' + Post.Author);
    MemoPost.Lines.Add(Format('[Score] %d    [Comments] %d    [Upvote ratio] %.2f',
      [Post.Score, Post.NumComments, Post.UpvoteRatio]));
    MemoPost.Lines.Add('[Created] ' + DateTimeToStr(Post.CreatedUTC));
    MemoPost.Lines.Add('');

    if Post.SelfText <> '' then
    begin
      MemoPost.Lines.Add('[Self text]');
      MemoPost.Lines.Add(Post.SelfText);
    end
    else
      MemoPost.Lines.Add('(No self text)');
  finally
    MemoPost.Lines.EndUpdate;
  end;
end;

{====================== COMMENTS =============================}

procedure TRedditViewer.LoadAndShowComments(const Permalink: string);
var
  Url: string;
begin
  TvComments.Items.BeginUpdate;
  try
    TvComments.Items.Clear;
    MemoComment.Clear;
  finally
    TvComments.Items.EndUpdate;
  end;

  Url := 'https://www.reddit.com' + Permalink + '.json?raw_json=1';

  TTask.Run(
    procedure
    var JsonText: string;
    begin
      try
        JsonText := HttpGetJson(Url);
        TThread.Queue(nil,
          procedure
          begin
            FillCommentsTree(JsonText);
          end);
      except
        on E: Exception do
          TThread.Queue(nil,
            procedure
            begin
              Application.MessageBox(PChar('Failed to load comments: ' + E.Message), 'Error', MB_ICONERROR);
            end);
      end;
    end);
end;

procedure TRedditViewer.FillCommentsTree(const JsonText: string);
var
  RootArr: TJSONArray;
  CommentsPart, DataObj, VChildren: TJSONValue;
  ChildrenArr: TJSONArray;
  I: Integer;
  ChildObj, ChildData: TJSONObject;
begin
  TvComments.Items.BeginUpdate;
  try
    TvComments.Items.Clear;

    RootArr := TJSONArray(TJSONObject.ParseJSONValue(JsonText));
    try
      if not Assigned(RootArr) or (RootArr.Count < 2) then Exit;

      CommentsPart := RootArr.Items[1];
      DataObj := (CommentsPart as TJSONObject).Values['data'];
      if not Assigned(DataObj) then Exit;

      VChildren := (DataObj as TJSONObject).Values['children'];
      if not Assigned(VChildren) then Exit;

      ChildrenArr := VChildren as TJSONArray;
      for I := 0 to ChildrenArr.Count - 1 do
      begin
        ChildObj := ChildrenArr.Items[I] as TJSONObject;
        if SameText(ChildObj.Values['kind'].Value, 't1') then
        begin
          ChildData := ChildObj.Values['data'] as TJSONObject;
          AddCommentNodeRecursive(nil, ChildData);
        end
        else
        if SameText(ChildObj.Values['kind'].Value, 'more') then
        begin
          // ignore "more" for this sample
        end;
      end;
    finally
      RootArr.Free;
    end;

    TvComments.FullExpand;
    if TvComments.Items.Count > 0 then
    begin
      TvComments.Selected := TvComments.Items[0];
      TvComments.Selected.MakeVisible;
      ShowSelectedComment;
    end;
  finally
    TvComments.Items.EndUpdate;
  end;
  UpdateStatusBar;
end;

procedure TRedditViewer.AddCommentNodeRecursive(const ParentNode: TTreeNode; const CommentObj: TJSONObject);
var
  Info: TCommentInfo;
  Author, Body: string;
  Score, Created: Integer;
  CreatedDT: TDateTime;
  Header: string;
  Node: TTreeNode;
  RepliesVal: TJSONValue;
  RepliesObj, RData: TJSONObject;
  RChildren: TJSONArray;
  I: Integer;
  ChildComment: TJSONObject;
begin
  Author := GetStr(CommentObj, 'author', '[deleted]');
  Body   := GetStr(CommentObj, 'body', '');
  Score  := GetInt(CommentObj, 'score', 0);
  Created := GetInt(CommentObj, 'created_utc', 0);
  CreatedDT := UnixToLocalDateTime(Created);

  Header := Format('%s  [score %d]  (%s)', [Author, Score, FormatDateTime('yyyy-mm-dd hh:nn', CreatedDT)]);

  if Assigned(ParentNode) then
    Node := TvComments.Items.AddChild(ParentNode, Header)
  else
    Node := TvComments.Items.Add(nil, Header);

  // Attach full data to this node (used by MemoComment)
  Info := TCommentInfo.Create;
  Info.Author := Author;
  Info.Body := Body;
  Info.Score := Score;
  Info.CreatedDT := CreatedDT;
  Node.Data := Info;

  // Recurse into replies
  RepliesVal := CommentObj.Values['replies'];
  if Assigned(RepliesVal) and (RepliesVal is TJSONObject) then
  begin
    RepliesObj := RepliesVal as TJSONObject;
    RData := RepliesObj.Values['data'] as TJSONObject;
    if Assigned(RData) then
    begin
      RChildren := RData.Values['children'] as TJSONArray;
      if Assigned(RChildren) then
        for I := 0 to RChildren.Count - 1 do
          if (RChildren.Items[I] is TJSONObject) and
             SameText((RChildren.Items[I] as TJSONObject).Values['kind'].Value, 't1') then
          begin
            ChildComment := ((RChildren.Items[I] as TJSONObject).Values['data']) as TJSONObject;
            if Assigned(ChildComment) then
              AddCommentNodeRecursive(Node, ChildComment);
          end;
    end;
  end;
end;

{====================== COMMENT SELECTION & CLEANUP ==========}

procedure TRedditViewer.ShowSelectedComment;
var
  Node: TTreeNode;
  Info: TCommentInfo;
begin
  MemoComment.Clear;

  Node := TvComments.Selected;
  if not Assigned(Node) then Exit;

  if Assigned(Node.Data) then
  begin
    Info := TCommentInfo(Node.Data);
    MemoComment.Lines.BeginUpdate;
    try
      MemoComment.Lines.Add(Format('%s  [score %d]  (%s)',
        [Info.Author, Info.Score, FormatDateTime('yyyy-mm-dd hh:nn', Info.CreatedDT)]));
      MemoComment.Lines.Add(StringOfChar('-', 40));
      if Info.Body <> '' then
        MemoComment.Lines.Add(Info.Body)
      else
        MemoComment.Lines.Add('(no text)');
    finally
      MemoComment.Lines.EndUpdate;
    end;
  end
  else
    MemoComment.Text := '(no data attached to this node)';
end;

procedure TRedditViewer.TvCommentsChange(Sender: TObject; Node: TTreeNode);
begin
  ShowSelectedComment;
end;

procedure TRedditViewer.TvCommentsClick(Sender: TObject);
begin
  ShowSelectedComment;
end;

procedure TRedditViewer.TvCommentsDeletion(Sender: TObject; Node: TTreeNode);
begin
  if Assigned(Node.Data) then
  begin
    TObject(Node.Data).Free;
    Node.Data := nil;
  end;
end;

{====================== AI ANALYSIS =============================}

procedure TRedditViewer.BtnAnalyzeClick(Sender: TObject);
var
  Sel: TListItem;
  Index: Integer;
  P: TPostItem;
  InputText, Sent: string;
begin
  Sel := LvPosts.Selected;
  if Sel = nil then
  begin
    ShowMessage('Select a post first.');
    Exit;
  end;

  Index := NativeInt(Sel.Data);
  if (Index < 0) or (Index >= FPosts.Count) then Exit;
  P := FPosts[Index];

  // Text to analyze: title + a chunk of selftext (truncate for cost/speed)
  InputText := P.Title + sLineBreak + sLineBreak + P.SelfText;
  if Length(InputText) > 6000 then
    SetLength(InputText, 6000);

  try
    Screen.Cursor := crHourGlass;
    Sent := AnalyzeSentimentViaProxy(InputText);
  finally
    Screen.Cursor := crDefault;
  end;

  FLastSentimentText := Format('Sentiment: %s  (model=%s, temp=%.1f)',
  [Sent, SENT_MODEL, SENT_TEMPERATURE]);
  UpdateStatusBar;

  {$IF declared(LblSentiment)}
    ShowSentimentBadge(Sent);
  {$IFEND}
end;

function TRedditViewer.PostJsonToWorker(const Url, Payload: string): string;
var
  Client: THTTPClient;
  Resp: IHTTPResponse;
  BodyText: string;
begin
  Client := THTTPClient.Create;
  try
    Client.UserAgent := 'DelphiRedditViewer/1.0';
    {$IF declared(THTTPSecureProtocol)}
    Client.SecureProtocols := [THTTPSecureProtocol.TLS12];
    {$IFEND}
    Resp := Client.Post(Url, TStringStream.Create(Payload, TEncoding.UTF8), nil,
      [TNameValuePair.Create('Content-Type','application/json')]);

    BodyText := Resp.ContentAsString(TEncoding.UTF8);
    if (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
      raise Exception.CreateFmt('Proxy HTTP %d: %s'#13#10'%s',
        [Resp.StatusCode, Resp.StatusText, BodyText]);

    Result := BodyText;
  finally
    Client.Free;
  end;
end;

function TRedditViewer.AnalyzeSentimentViaProxy(const Text: string): string;
var
  Prompt, Payload, JsonStr, OutputText: string;
  Root: TJSONObject;
begin
  Prompt :=
    'You are a strict sentiment classifier. ' +
    'Return exactly one word: good, neutral, or bad.' + sLineBreak +
    'Text:' + sLineBreak + Text;

  // SIMPLE Responses payload
  Payload :=
    '{' +
      '"model":'        + JsonQuote(SENT_MODEL) + ',' +
      '"temperature":'  + FormatFloat('0.0#', SENT_TEMPERATURE, TFormatSettings.Invariant) + ',' +
      '"input":'        + JsonQuote(Prompt) +
    '}';

  JsonStr := PostJsonToWorker(WORKER_URL, Payload);

  // Parse response: check both SIMPLE and standard response formats
  // Try output_text first, then first message content text
  Root := TJSONObject(TJSONObject.ParseJSONValue(JsonStr));
  try
    if Assigned(Root) and Assigned(Root.Values['output_text']) then
      OutputText := Root.Values['output_text'].Value
    else if Assigned(Root) and Assigned(Root.Values['output']) then
    begin
      var OutArr := Root.Values['output'] as TJSONArray;
      if (OutArr <> nil) and (OutArr.Count > 0) then
      begin
        var Out0 := OutArr.Items[0] as TJSONObject;
        var Cont := Out0.Values['content'] as TJSONArray;
        if (Cont <> nil) and (Cont.Count > 0) then
        begin
          var First := Cont.Items[0] as TJSONObject;
          if Assigned(First.Values['text']) then
            OutputText := First.Values['text'].Value;
        end;
      end;
    end;
  finally
    Root.Free;
  end;

  OutputText := Trim(LowerCase(OutputText));
  if StartsText('good', OutputText) or StartsText('pos', OutputText) then Result := 'good'
  else if StartsText('bad', OutputText) or StartsText('neg', OutputText) then Result := 'bad'
  else if StartsText('neu', OutputText) then Result := 'neutral'
  else Result := 'neutral';
end;

procedure TRedditViewer.ShowSentimentBadge(const Sent: string);
begin
  if SameText(Sent,'good') then begin
    LblSentiment.Caption := 'GOOD';
    LblSentiment.Font.Color := clGreen;
  end
  else if SameText(Sent,'bad') then begin
    LblSentiment.Caption := 'BAD';
    LblSentiment.Font.Color := clRed;
  end
  else begin
    LblSentiment.Caption := 'NEUTRAL';
    LblSentiment.Font.Color := clGray;
  end;
end;

end.

