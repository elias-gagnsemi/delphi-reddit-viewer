object RedditViewer: TRedditViewer
  Left = 0
  Top = 0
  Caption = 'RedditViewer'
  ClientHeight = 720
  ClientWidth = 1280
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poDesigned
  TextHeight = 15
  object LblSentiment: TLabel
    Left = 1171
    Top = 16
    Width = 85
    Height = 21
    Caption = 'Sentiment?'
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -16
    Font.Name = 'Segoe UI'
    Font.Style = [fsBold]
    ParentFont = False
  end
  object EditSubreddit: TEdit
    Left = 8
    Top = 16
    Width = 121
    Height = 23
    TabOrder = 0
    Text = 'delphi'
  end
  object BtnLoad: TButton
    Left = 135
    Top = 16
    Width = 106
    Height = 24
    Caption = 'Load Posts'
    TabOrder = 1
    OnClick = BtnLoadClick
  end
  object LvPosts: TListView
    Left = 8
    Top = 46
    Width = 746
    Height = 204
    Columns = <
      item
        Caption = 'Title'
        Width = 400
      end
      item
        Caption = 'Author'
        Width = 100
      end
      item
        Caption = 'Score'
      end
      item
        Caption = 'Comments'
      end
      item
        Caption = 'Created'
        Width = 100
      end>
    TabOrder = 2
    ViewStyle = vsReport
    OnSelectItem = LvPostsSelectItem
  end
  object MemoPost: TMemo
    Left = 760
    Top = 46
    Width = 512
    Height = 204
    Lines.Strings = (
      'MemoPost')
    ReadOnly = True
    ScrollBars = ssVertical
    TabOrder = 3
  end
  object TvComments: TTreeView
    Left = 8
    Top = 256
    Width = 746
    Height = 402
    Indent = 19
    TabOrder = 4
  end
  object MemoComment: TMemo
    Left = 760
    Top = 256
    Width = 512
    Height = 402
    Lines.Strings = (
      'MemoComment')
    ReadOnly = True
    ScrollBars = ssVertical
    TabOrder = 5
  end
  object StatusBar: TStatusBar
    Left = 0
    Top = 664
    Width = 1280
    Height = 56
    Panels = <>
    SimplePanel = True
  end
  object BtnAnalyze: TButton
    Left = 904
    Top = 16
    Width = 245
    Height = 24
    Caption = 'Analyze Post Sentiment (with OpenAI)'
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -12
    Font.Name = 'Segoe UI'
    Font.Style = []
    ParentFont = False
    TabOrder = 7
    OnClick = BtnAnalyzeClick
  end
end
