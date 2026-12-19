unit fb2blocklist;
{ Список блоков секции для WYSIWYG-редактора FB2 (M2).

  Каждый блок секции (заголовок, абзац, подзаголовок, прочий блок)
  показывается отдельным элементом TFb2BlockView с отрисовкой inline-разметки
  (strong/emphasis/strikethrough/sub/sup/code/a/image). Абзацы, подзаголовки
  и заголовок из одного абзаца редактируются на месте: по двойному клику или
  Enter поверх блока открывается TMemo с простым текстом. Правки сразу
  применяются к модели через TFb2Document (серия правок одного сеанса
  объединяется в одну транзакцию Undo по ключу сеанса). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Controls, StdCtrls, Graphics, Forms, LCLType,
  LazUTF8,
  fb2_structures, fb2_inline, fb2_edit;

type
  TFb2BlockKind = (fbkTitle, fbkEpigraph, fbkParagraph, fbkSubtitle,
    fbkEmptyLine, fbkCite, fbkPoem, fbkTable, fbkImage, fbkOther);
  TFb2BlockList = class;

  { Один элемент списка блоков секции. }
  TFb2BlockItem = class
  public
    Section: TSection;
    Block: TFb2Object;          { nil для заголовка секции }
    TitleParagraph: TParagraph; { заголовок, если это ровно один абзац }
    Kind: TFb2BlockKind;
    Caption: UnicodeString;     { для fbkOther и нередактируемого заголовка }
    function InlineNodes: TFb2ObjectList;
    function CanEdit: Boolean;
    function DisplayText: UnicodeString;
  end;

  { Контрол одного блока: отрисовка inline-разметки и активация правки. }
  TFb2BlockView = class(TCustomControl)
  private
    FList: TFb2BlockList;
    FItem: TFb2BlockItem;
    FSelected: Boolean;
    FEditing: Boolean;
    procedure ViewClick(Sender: TObject);
    procedure ViewDblClick(Sender: TObject);
    procedure ViewKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure SetSelected(const Value: Boolean);
    procedure SetEditing(const Value: Boolean);
  public
    constructor Create(AOwner: TComponent; AList: TFb2BlockList;
      AItem: TFb2BlockItem); reintroduce;
    function CalcHeight(AWidth: Integer): Integer;
    procedure Paint; override;
    property Item: TFb2BlockItem read FItem;
    property Selected: Boolean read FSelected write SetSelected;
    property Editing: Boolean read FEditing write SetEditing;
  end;

  TFb2BlockStatusEvent = procedure(Sender: TObject;
    const AText: UnicodeString) of object;
  TFb2BlockComplexEvent = procedure(Sender: TObject;
    AItem: TFb2BlockItem) of object;

  { Прокручиваемый список блоков выбранной секции. }
  TFb2BlockList = class(TScrollBox)
  private
    FDoc: TFb2Document;
    FSection: TSection;
    FItems: TList;
    FViews: TList;
    FSelected: Integer;
    FInLayout: Boolean;
    FBusy: Boolean;
    FEditMemo: TMemo;
    FEditIndex: Integer;
    FEditItem: TFb2BlockItem;
    FEditNodes: TFb2ObjectList;
    FEditSession: Integer;
    FEditLoading: Boolean;
    FMeasure: TBitmap;
    FOnChanged: TNotifyEvent;
    FOnStatus: TFb2BlockStatusEvent;
    FOnEditComplex: TFb2BlockComplexEvent;
    procedure ClearItems;
    procedure BuildItems;
    procedure BuildViews;
    procedure LayoutViews;
    procedure ViewClicked(AView: TFb2BlockView);
    procedure ViewActivated(AView: TFb2BlockView);
    procedure MemoChanged(Sender: TObject);
    procedure MemoKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure SetSelectedIndex(AValue: Integer);
    procedure SetStatus(const AText: UnicodeString);
    procedure NotifyChanged;
    function MeasureCanvas: TCanvas;
  protected
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetDocument(ADoc: TFb2Document);
    procedure ShowSection(ASection: TSection);
    procedure RefreshViews;
    procedure FinishEdit;
    function Editing: Boolean;
    function ApplyStyleToSelection(const ATag: UnicodeString;
      const AStyleName: UnicodeString = '';
      const AHref: UnicodeString = '';
      const ALinkType: UnicodeString = ''): Boolean;
    function RemoveStyleFromSelection(const ATag: UnicodeString;
      const AStyleName: UnicodeString = ''): Boolean;
    function BlockCount: Integer;
    function BlockItem(AIndex: Integer): TFb2BlockItem;
    function BlockView(AIndex: Integer): TFb2BlockView;
    function SelectedItem: TFb2BlockItem;
    function IndexOfBlock(ABlock: TFb2Object): Integer;
    procedure SelectBlockIndex(AIndex: Integer);
    procedure EditBlock(AIndex: Integer);
    function InsertNoteLink(const ANoteText: UnicodeString;
      out ANoteId: UnicodeString): Boolean;
    property Section: TSection read FSection;
    property Document: TFb2Document read FDoc write SetDocument;
    property SelectedIndex: Integer read FSelected;
    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;
    property OnStatus: TFb2BlockStatusEvent read FOnStatus write FOnStatus;
    property OnEditComplex: TFb2BlockComplexEvent read FOnEditComplex
      write FOnEditComplex;
  end;

implementation

type
  TFb2RunFlag = (rfBold, rfItalic, rfStrike, rfSub, rfSup, rfCode, rfLink,
    rfImage);
  TFb2RunFlags = set of TFb2RunFlag;
  TFb2RenderRun = record
    Text: UnicodeString;
    Flags: TFb2RunFlags;
  end;
  TFb2RenderRuns = array of TFb2RenderRun;

const
  PAD_X = 8;
  PAD_Y = 4;

procedure AppendRenderRun(var ARuns: TFb2RenderRuns; const AText: UnicodeString;
  AFlags: TFb2RunFlags);
begin
  if AText = '' then
    Exit;
  if (Length(ARuns) > 0) and (ARuns[High(ARuns)].Flags = AFlags) then
    ARuns[High(ARuns)].Text := ARuns[High(ARuns)].Text + AText
  else
  begin
    SetLength(ARuns, Length(ARuns) + 1);
    ARuns[High(ARuns)].Text := AText;
    ARuns[High(ARuns)].Flags := AFlags;
  end;
end;

procedure CollectRenderRuns(ANodes: TFb2ObjectList; AFlags: TFb2RunFlags;
  var ARuns: TFb2RenderRuns);
var
  I: Integer;
  Node: TStyleNode;
  F: TFb2RunFlags;
begin
  if ANodes = nil then
    Exit;
  for I := 0 to ANodes.Count - 1 do
  begin
    if not (ANodes[I] is TStyleNode) then
      Continue;
    Node := TStyleNode(ANodes[I]);
    if Node.Tag = TEXT_NODE_NAME then
      AppendRenderRun(ARuns, Node.Text, AFlags)
    else if Node.Tag = 'image' then
      AppendRenderRun(ARuns, '□', AFlags + [rfImage])
    else
    begin
      F := AFlags;
      if Node.Tag = 'strong' then
        Include(F, rfBold)
      else if Node.Tag = 'emphasis' then
        Include(F, rfItalic)
      else if Node.Tag = 'strikethrough' then
        Include(F, rfStrike)
      else if Node.Tag = 'sub' then
        Include(F, rfSub)
      else if Node.Tag = 'sup' then
        Include(F, rfSup)
      else if Node.Tag = 'code' then
        Include(F, rfCode)
      else if Node.Tag = 'a' then
        Include(F, rfLink);
      CollectRenderRuns(Node.Children, F, ARuns);
    end;
  end;
end;

procedure SplitRunsToPieces(const ARuns: TFb2RenderRuns;
  var APieces: TFb2RenderRuns);
var
  I, K, StartPos: Integer;
  S: UnicodeString;
begin
  SetLength(APieces, 0);
  for I := 0 to High(ARuns) do
  begin
    S := ARuns[I].Text;
    K := 1;
    while K <= Length(S) do
      if S[K] = ' ' then
      begin
        AppendRenderRun(APieces, ' ', ARuns[I].Flags);
        Inc(K);
      end
      else
      begin
        StartPos := K;
        while (K <= Length(S)) and (S[K] <> ' ') do
          Inc(K);
        AppendRenderRun(APieces, Copy(S, StartPos, K - StartPos),
          ARuns[I].Flags);
      end;
  end;
end;

procedure ApplyRunFont(ACanvas: TCanvas; ABaseFont: TFont;
  AFlags: TFb2RunFlags; ABaseSize: Integer);
var
  Styles: TFontStyles;
begin
  ACanvas.Font.Assign(ABaseFont);
  Styles := ACanvas.Font.Style;
  if rfBold in AFlags then
    Include(Styles, fsBold);
  if rfItalic in AFlags then
    Include(Styles, fsItalic);
  if rfStrike in AFlags then
    Include(Styles, fsStrikeOut);
  if rfLink in AFlags then
  begin
    Include(Styles, fsUnderline);
    ACanvas.Font.Color := clBlue;
  end;
  if rfCode in AFlags then
    ACanvas.Font.Color := clNavy;
  if rfImage in AFlags then
    ACanvas.Font.Color := clGray;
  if (rfSub in AFlags) or (rfSup in AFlags) then
    if ABaseSize > 0 then
      ACanvas.Font.Size := Max(6, ABaseSize * 3 div 4);
  ACanvas.Font.Style := Styles;
end;

{ ===================== TFb2BlockItem ===================== }

function TFb2BlockItem.InlineNodes: TFb2ObjectList;
begin
  Result := nil;
  case Kind of
    fbkTitle:
      if TitleParagraph <> nil then
        Result := TitleParagraph.Content;
    fbkParagraph:
      if Block is TParagraph then
        Result := TParagraph(Block).Content;
    fbkSubtitle:
      if Block is TSubtitle then
        Result := TSubtitle(Block).Content;
  end;
end;

function TFb2BlockItem.CanEdit: Boolean;
begin
  Result := InlineNodes <> nil;
end;

function TFb2BlockItem.DisplayText: UnicodeString;
begin
  if InlineNodes = nil then
    Result := Caption
  else
    Result := InlineText(InlineNodes);
end;

{ ===================== TFb2BlockView ===================== }

constructor TFb2BlockView.Create(AOwner: TComponent; AList: TFb2BlockList;
  AItem: TFb2BlockItem);
begin
  inherited Create(AOwner);
  FList := AList;
  FItem := AItem;
  Parent := AList;
  TabStop := True;
  Font.Assign(AList.Font);
  if FItem <> nil then
    case FItem.Kind of
      fbkTitle:
        begin
          Font.Style := [fsBold];
          if Font.Size > 0 then
            Font.Size := Font.Size + 2;
        end;
      fbkSubtitle: Font.Style := [fsBold];
      fbkOther, fbkEpigraph, fbkCite, fbkPoem, fbkTable, fbkImage:
        begin
          Font.Style := [fsItalic];
          Font.Color := clGray;
        end;
    end;
  OnClick := @ViewClick;
  OnDblClick := @ViewDblClick;
  OnKeyDown := @ViewKeyDown;
end;

procedure TFb2BlockView.ViewClick(Sender: TObject);
begin
  FList.ViewClicked(Self);
end;

procedure TFb2BlockView.ViewDblClick(Sender: TObject);
begin
  FList.ViewActivated(Self);
end;

procedure TFb2BlockView.ViewKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    FList.ViewActivated(Self);
    Key := 0;
  end;
end;

procedure TFb2BlockView.SetSelected(const Value: Boolean);
begin
  if FSelected = Value then
    Exit;
  FSelected := Value;
  Invalidate;
end;

procedure TFb2BlockView.SetEditing(const Value: Boolean);
begin
  if FEditing = Value then
    Exit;
  FEditing := Value;
  Invalidate;
end;

function TFb2BlockView.CalcHeight(AWidth: Integer): Integer;
var
  Runs, Pieces: TFb2RenderRuns;
  I, X, Y, LineH, PieceW, BaseSize: Integer;
  C: TCanvas;
begin
  Result := 16;
  if FItem = nil then
    Exit;
  SetLength(Runs, 0);
  if FItem.InlineNodes = nil then
    AppendRenderRun(Runs, FItem.DisplayText, [])
  else
    CollectRenderRuns(FItem.InlineNodes, [], Runs);
  C := FList.MeasureCanvas;
  C.Font.Assign(Font);
  BaseSize := C.Font.Size;
  LineH := C.TextHeight('Ag') + 2;
  if LineH < 12 then
    LineH := 12;
  X := PAD_X;
  Y := PAD_Y;
  if Length(Runs) = 0 then
  begin
    Result := Y + Y + LineH div 2;
    Exit;
  end;
  SplitRunsToPieces(Runs, Pieces);
  for I := 0 to High(Pieces) do
  begin
    if Pieces[I].Text = '' then
      Continue;
    ApplyRunFont(C, Font, Pieces[I].Flags, BaseSize);
    PieceW := C.TextWidth(UTF8Encode(Pieces[I].Text));
    if (Pieces[I].Text <> ' ') and (X > PAD_X) and
       (X + PieceW > AWidth - PAD_X) then
    begin
      Inc(Y, LineH);
      X := PAD_X;
    end;
    Inc(X, PieceW);
  end;
  Result := Y + LineH + PAD_Y;
end;

procedure TFb2BlockView.Paint;
var
  Runs, Pieces: TFb2RenderRuns;
  I, X, Y, LineH, PieceW, BaseSize, YOff: Integer;
  C: TCanvas;
  R: TRect;
begin
  C := Canvas;
  R := ClientRect;
  C.Brush.Style := bsSolid;
  if FSelected then
    C.Brush.Color := clInfoBk
  else
    C.Brush.Color := Color;
  C.FillRect(R);
  if FEditing then
  begin
    C.Brush.Style := bsClear;
    C.Pen.Color := clHighlight;
    C.Pen.Width := 1;
    C.Rectangle(R);
  end;
  if FItem = nil then
    Exit;
  SetLength(Runs, 0);
  if FItem.InlineNodes = nil then
    AppendRenderRun(Runs, FItem.DisplayText, [])
  else
    CollectRenderRuns(FItem.InlineNodes, [], Runs);
  if Length(Runs) = 0 then
    Exit;
  C.Font.Assign(Font);
  BaseSize := C.Font.Size;
  LineH := C.TextHeight('Ag') + 2;
  if LineH < 12 then
    LineH := 12;
  SplitRunsToPieces(Runs, Pieces);
  C.Brush.Style := bsClear;
  X := PAD_X;
  Y := PAD_Y;
  for I := 0 to High(Pieces) do
  begin
    if Pieces[I].Text = '' then
      Continue;
    ApplyRunFont(C, Font, Pieces[I].Flags, BaseSize);
    PieceW := C.TextWidth(UTF8Encode(Pieces[I].Text));
    if (Pieces[I].Text <> ' ') and (X > PAD_X) and
       (X + PieceW > Width - PAD_X) then
    begin
      Inc(Y, LineH);
      X := PAD_X;
    end;
    if Pieces[I].Text <> ' ' then
    begin
      YOff := 0;
      if rfSup in Pieces[I].Flags then
        YOff := -(LineH div 4)
      else if rfSub in Pieces[I].Flags then
        YOff := LineH div 4;
      C.TextOut(X, Y + YOff, UTF8Encode(Pieces[I].Text));
    end;
    Inc(X, PieceW);
  end;
end;

{ ===================== TFb2BlockList ===================== }

function FirstParagraphInList(List: TFb2ObjectList): UnicodeString;
var
  I: Integer;
begin
  Result := '';
  if List = nil then
    Exit;
  for I := 0 to List.Count - 1 do
    if List[I] is TParagraph then
    begin
      Result := InlineText(TParagraph(List[I]).Content);
      if Result <> '' then
        Exit;
    end;
end;

function ContainerPreview(const Prefix: UnicodeString;
  List: TFb2ObjectList): UnicodeString;
var
  S: UnicodeString;
begin
  S := FirstParagraphInList(List);
  if Length(S) > 60 then
    S := Copy(S, 1, 60) + '…';
  if S <> '' then
    Result := Prefix + ' ' + S
  else
    Result := Prefix;
end;

function BlockSummary(Obj: TFb2Object): UnicodeString;
var
  P: TPoem;
  I, Stanzas: Integer;
  S: UnicodeString;
begin
  if Obj is TEmptyLine then
    Result := ''
  else if Obj is TCite then
    Result := ContainerPreview('[Цитата]', TCite(Obj).Items)
  else if Obj is TPoem then
  begin
    P := TPoem(Obj);
    Stanzas := 0;
    S := '';
    for I := 0 to P.Items.Count - 1 do
      if P.Items[I] is TStanza then
      begin
        Inc(Stanzas);
        if (S = '') and (TStanza(P.Items[I]).Verses.Count > 0) and
           (TStanza(P.Items[I]).Verses[0] is TParagraph) then
          S := InlineText(TParagraph(TStanza(P.Items[I]).Verses[0]).Content);
      end;
    Result := '[Стихотворение: строф — ' + IntToStr(Stanzas) + ']';
    if S <> '' then
    begin
      if Length(S) > 40 then
        S := Copy(S, 1, 40) + '…';
      Result := Result + ' ' + S;
    end;
  end
  else if Obj is TTable then
    Result := '[Таблица: строк — ' + IntToStr(TTable(Obj).Rows.Count) + ']'
  else if Obj is TImage then
  begin
    Result := '[Картинка: ' + TImage(Obj).Href + ']';
    if TImage(Obj).Alt <> '' then
      Result := Result + ' ' + TImage(Obj).Alt;
  end
  else if Obj is TEpigraph then
    Result := ContainerPreview('[Эпиграф]', TEpigraph(Obj).Items)
  else if Obj is TTitle then
    Result := '[Заголовок]'
  else
    Result := '[Блок]';
end;

constructor TFb2BlockList.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FItems := TList.Create;
  FViews := TList.Create;
  FMeasure := TBitmap.Create;
  FMeasure.SetSize(1, 1);
  FSelected := -1;
  FEditIndex := -1;
  AutoScroll := True;
  BorderStyle := bsNone;
  Color := clWhite;
  ParentColor := False;
  Font.Size := 10;
  FMeasure.Canvas.Font.Assign(Font);
  HorzScrollBar.Visible := False;
end;

destructor TFb2BlockList.Destroy;
begin
  FinishEdit;
  FreeAndNil(FEditMemo);
  ClearItems;
  FreeAndNil(FMeasure);
  FreeAndNil(FViews);
  FreeAndNil(FItems);
  inherited Destroy;
end;

function TFb2BlockList.MeasureCanvas: TCanvas;
begin
  Result := FMeasure.Canvas;
end;

procedure TFb2BlockList.ClearItems;
var
  I: Integer;
begin
  FBusy := True;
  try
    if FViews <> nil then
    begin
      for I := 0 to FViews.Count - 1 do
        TFb2BlockView(FViews[I]).Free;
      FViews.Clear;
    end;
    if FItems <> nil then
    begin
      for I := 0 to FItems.Count - 1 do
        TObject(FItems[I]).Free;
      FItems.Clear;
    end;
    FSelected := -1;
    FEditIndex := -1;
    FEditItem := nil;
    FEditNodes := nil;
  finally
    FBusy := False;
  end;
end;

procedure TFb2BlockList.BuildItems;
var
  I: Integer;
  Item: TFb2BlockItem;
  Obj: TFb2Object;
  S: UnicodeString;
begin
  if FSection = nil then
    Exit;
  if FSection.Title <> nil then
  begin
    Item := TFb2BlockItem.Create;
    Item.Section := FSection;
    Item.Kind := fbkTitle;
    Item.TitleParagraph := nil;
    if (FSection.Title.Items.Count = 1) and
       (FSection.Title.Items[0] is TParagraph) then
      Item.TitleParagraph := TParagraph(FSection.Title.Items[0]);
    if Item.TitleParagraph = nil then
    begin
      S := '';
      for I := 0 to FSection.Title.Items.Count - 1 do
        if FSection.Title.Items[I] is TParagraph then
        begin
          if S <> '' then
            S := S + ' / ';
          S := S + InlineText(TParagraph(FSection.Title.Items[I]).Content);
        end;
      if S = '' then
        Item.Caption := '[Заголовок]'
      else
        Item.Caption := '[Заголовок: ' + S + ']';
    end;
    FItems.Add(Item);
  end;
  { Эпиграфы секции (идут после заголовка, до контента). }
  for I := 0 to FSection.Epigraphs.Count - 1 do
    if FSection.Epigraphs[I] is TEpigraph then
    begin
      Item := TFb2BlockItem.Create;
      Item.Section := FSection;
      Item.Block := FSection.Epigraphs[I];
      Item.Kind := fbkEpigraph;
      Item.Caption := BlockSummary(Item.Block);
      FItems.Add(Item);
    end;
  for I := 0 to FSection.Content.Count - 1 do
  begin
    Obj := FSection.Content[I];
    Item := TFb2BlockItem.Create;
    Item.Section := FSection;
    Item.Block := Obj;
    if Obj is TParagraph then
      Item.Kind := fbkParagraph
    else if Obj is TSubtitle then
      Item.Kind := fbkSubtitle
    else if Obj is TEmptyLine then
      Item.Kind := fbkEmptyLine
    else if Obj is TCite then
      Item.Kind := fbkCite
    else if Obj is TPoem then
      Item.Kind := fbkPoem
    else if Obj is TTable then
      Item.Kind := fbkTable
    else if Obj is TImage then
      Item.Kind := fbkImage
    else
      Item.Kind := fbkOther;
    if Item.Kind = fbkEmptyLine then
      Item.Caption := ''
    else if Item.Kind <> fbkParagraph then
      Item.Caption := BlockSummary(Obj);
    FItems.Add(Item);
  end;
end;

procedure TFb2BlockList.BuildViews;
var
  I: Integer;
begin
  FBusy := True;
  try
    for I := 0 to FItems.Count - 1 do
      FViews.Add(TFb2BlockView.Create(Self, Self,
        TFb2BlockItem(FItems[I])));
  finally
    FBusy := False;
  end;
end;

procedure TFb2BlockList.LayoutViews;
var
  I, Y, W, H: Integer;
  View: TFb2BlockView;
begin
  if FViews = nil then
    Exit;
  if FBusy or FInLayout then
    Exit;
  FInLayout := True;
  try
    W := ClientWidth - 12;
    if W < 120 then
      W := 120;
    Y := 4;
    for I := 0 to FViews.Count - 1 do
    begin
      View := TFb2BlockView(FViews[I]);
      H := View.CalcHeight(W);
      if H < 16 then
        H := 16;
      { Одним SetBounds: промежуточная высота 16 заставляла AutoScroll
        прятать/показывать полосу прокрутки и зацикливать раскладку. }
      View.SetBounds(6, Y, W, H);
      Inc(Y, H + 2);
    end;
    if (FEditMemo <> nil) and (FEditIndex >= 0) and
       (FEditIndex < FViews.Count) then
    begin
      View := TFb2BlockView(FViews[FEditIndex]);
      FEditMemo.SetBounds(View.Left, View.Top, View.Width,
        Max(View.Height, 26));
    end;
  finally
    FInLayout := False;
  end;
end;

procedure TFb2BlockList.Resize;
begin
  inherited Resize;
  LayoutViews;
end;

procedure TFb2BlockList.SetDocument(ADoc: TFb2Document);
begin
  FDoc := ADoc;
end;

procedure TFb2BlockList.ShowSection(ASection: TSection);
begin
  { Не вызываем FinishEdit/LayoutViews: старые виды могут ссылаться на уже
    удалённые/заменённые объекты книги (после правки/Undo). Просто гасим
    редактор и пересобираем список. }
  if FEditMemo <> nil then
    FEditMemo.Visible := False;
  if (FEditIndex >= 0) and (FEditIndex < FViews.Count) then
    TFb2BlockView(FViews[FEditIndex]).Editing := False;
  FEditIndex := -1;
  FEditItem := nil;
  FEditNodes := nil;
  FSection := ASection;
  ClearItems;
  if FSection <> nil then
  begin
    BuildItems;
    BuildViews;
    LayoutViews;
    if FViews.Count > 0 then
      SetSelectedIndex(0);
  end;
end;

procedure TFb2BlockList.RefreshViews;
var
  I: Integer;
begin
  for I := 0 to FViews.Count - 1 do
    TFb2BlockView(FViews[I]).Invalidate;
end;

procedure TFb2BlockList.SetSelectedIndex(AValue: Integer);
var
  I: Integer;
begin
  if (AValue < -1) or (AValue >= FViews.Count) then
    Exit;
  if FSelected = AValue then
    Exit;
  FSelected := AValue;
  for I := 0 to FViews.Count - 1 do
    TFb2BlockView(FViews[I]).Selected := (I = FSelected);
end;

procedure TFb2BlockList.SetStatus(const AText: UnicodeString);
begin
  if Assigned(FOnStatus) then
    FOnStatus(Self, AText);
end;

procedure TFb2BlockList.NotifyChanged;
begin
  if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

function TFb2BlockList.BlockCount: Integer;
begin
  Result := FItems.Count;
end;

function TFb2BlockList.BlockItem(AIndex: Integer): TFb2BlockItem;
begin
  if (AIndex < 0) or (AIndex >= FItems.Count) then
    Result := nil
  else
    Result := TFb2BlockItem(FItems[AIndex]);
end;

function TFb2BlockList.BlockView(AIndex: Integer): TFb2BlockView;
begin
  if (AIndex < 0) or (AIndex >= FViews.Count) then
    Result := nil
  else
    Result := TFb2BlockView(FViews[AIndex]);
end;

function TFb2BlockList.SelectedItem: TFb2BlockItem;
begin
  if (FSelected >= 0) and (FSelected < FItems.Count) then
    Result := TFb2BlockItem(FItems[FSelected])
  else
    Result := nil;
end;

function TFb2BlockList.IndexOfBlock(ABlock: TFb2Object): Integer;
var
  I: Integer;
begin
  Result := -1;
  if ABlock = nil then
    Exit;
  for I := 0 to FItems.Count - 1 do
    if TFb2BlockItem(FItems[I]).Block = ABlock then
      Exit(I);
end;

procedure TFb2BlockList.SelectBlockIndex(AIndex: Integer);
begin
  SetSelectedIndex(AIndex);
end;

function TFb2BlockList.InsertNoteLink(const ANoteText: UnicodeString;
  out ANoteId: UnicodeString): Boolean;
var
  NoteSec: TSection;
begin
  Result := False;
  ANoteId := '';
  if (FDoc = nil) or (FEditMemo = nil) or not FEditMemo.Visible or
     (FEditNodes = nil) or (FEditMemo.SelLength <= 0) then
  begin
    SetStatus('Выделите текст в редактируемом блоке для сноски');
    Exit;
  end;
  Result := FDoc.InsertNoteLink(FEditNodes, FEditMemo.SelStart,
    FEditMemo.SelLength, ANoteText, ANoteId, NoteSec);
end;

procedure TFb2BlockList.ViewClicked(AView: TFb2BlockView);
var
  Idx: Integer;
begin
  Idx := FViews.IndexOf(AView);
  if Idx < 0 then
    Exit;
  if (FEditIndex <> -1) and (FEditIndex <> Idx) then
    FinishEdit;
  SetSelectedIndex(Idx);
  if AView.CanFocus then
    AView.SetFocus;
  if TFb2BlockItem(FItems[Idx]).CanEdit then
    SetStatus('Двойной клик или Enter — редактировать блок')
  else if TFb2BlockItem(FItems[Idx]).Kind in [fbkEpigraph, fbkCite, fbkPoem,
    fbkTable, fbkImage] then
    SetStatus('Двойной клик или Enter — открыть редактор блока')
  else
    SetStatus('Блок только для просмотра (пустая строка / служебный блок)');
end;

procedure TFb2BlockList.ViewActivated(AView: TFb2BlockView);
var
  Idx: Integer;
begin
  Idx := FViews.IndexOf(AView);
  if Idx < 0 then
    Exit;
  EditBlock(Idx);
end;

procedure TFb2BlockList.EditBlock(AIndex: Integer);
var
  Item: TFb2BlockItem;
  View: TFb2BlockView;
begin
  if (AIndex < 0) or (AIndex >= FItems.Count) then
    Exit;
  Item := TFb2BlockItem(FItems[AIndex]);
  if not Item.CanEdit then
  begin
    if (Item.Kind in [fbkEpigraph, fbkCite, fbkPoem, fbkTable, fbkImage]) and
       Assigned(FOnEditComplex) then
    begin
      if (FEditMemo <> nil) and (FEditIndex <> -1) then
        FinishEdit;
      SetSelectedIndex(AIndex);
      FOnEditComplex(Self, Item);
      Exit;
    end;
    if Item.Kind = fbkEmptyLine then
      SetStatus('Пустая строка: удалить или переместить кнопками блоков')
    else
      SetStatus('Для этого блока редактор не предусмотрен');
    Exit;
  end;
  if FEditIndex = AIndex then
  begin
    if FEditMemo <> nil then
      FEditMemo.SetFocus;
    Exit;
  end;
  if (FEditMemo <> nil) and (FEditIndex <> -1) then
    FinishEdit;
  if FEditMemo = nil then
  begin
    FEditMemo := TMemo.Create(Self);
    FEditMemo.Parent := Self;
    FEditMemo.BorderStyle := bsSingle;
    FEditMemo.WordWrap := True;
    FEditMemo.ScrollBars := ssAutoVertical;
    FEditMemo.Font.Assign(Font);
    FEditMemo.Color := clWhite;
    FEditMemo.OnChange := @MemoChanged;
    FEditMemo.OnKeyDown := @MemoKeyDown;
    FEditMemo.Visible := False;
  end;
  SetSelectedIndex(AIndex);
  FEditItem := Item;
  FEditNodes := Item.InlineNodes;
  FEditIndex := AIndex;
  Inc(FEditSession);
  FEditLoading := True;
  try
    FEditMemo.Text := UTF8Encode(Item.DisplayText);
  finally
    FEditLoading := False;
  end;
  View := TFb2BlockView(FViews[AIndex]);
  View.Editing := True;
  FEditMemo.SetBounds(View.Left, View.Top, View.Width, Max(View.Height, 26));
  FEditMemo.Visible := True;
  FEditMemo.BringToFront;
  FEditMemo.SetFocus;
  FEditMemo.SelStart := UTF8Length(FEditMemo.Text);
  FEditMemo.SelLength := 0;
  SetStatus('Правка блока: Enter — завершить, Shift+Enter — перенос строки');
end;

procedure TFb2BlockList.MemoChanged(Sender: TObject);
var
  NewText, Key: UnicodeString;
  S8: string;
begin
  if FEditLoading or (FEditMemo = nil) or (FEditItem = nil) or
     (FDoc = nil) then
    Exit;
  S8 := FEditMemo.Text;
  S8 := StringReplace(S8, #13#10, #10, [rfReplaceAll]);
  NewText := UTF8ToString(S8);
  Key := 'blk' + IntToStr(FEditSession);
  case FEditItem.Kind of
    fbkTitle:
      if FEditItem.Section <> nil then
        FDoc.SetSectionTitle(FEditItem.Section, NewText, Key);
    fbkParagraph:
      if FEditItem.Block is TParagraph then
        FDoc.SetParagraphText(TParagraph(FEditItem.Block), NewText, Key);
    fbkSubtitle:
      if FEditItem.Block is TSubtitle then
        FDoc.SetSubtitleText(TSubtitle(FEditItem.Block), NewText, Key);
  end;
  NotifyChanged;
end;

procedure TFb2BlockList.MemoKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    FinishEdit;
    Key := 0;
  end
  else if (Key = VK_RETURN) and not (ssShift in Shift) then
  begin
    FinishEdit;
    Key := 0;
  end;
end;

procedure TFb2BlockList.FinishEdit;
var
  Idx: Integer;
  View: TFb2BlockView;
begin
  Idx := FEditIndex;
  if FEditMemo <> nil then
    FEditMemo.Visible := False;
  FEditIndex := -1;
  FEditItem := nil;
  FEditNodes := nil;
  if (Idx >= 0) and (Idx < FViews.Count) then
  begin
    View := TFb2BlockView(FViews[Idx]);
    View.Editing := False;
  end;
  LayoutViews;
end;

function TFb2BlockList.Editing: Boolean;
begin
  Result := (FEditMemo <> nil) and FEditMemo.Visible and
    (FEditIndex >= 0);
end;

function TFb2BlockList.ApplyStyleToSelection(const ATag: UnicodeString;
  const AStyleName: UnicodeString; const AHref: UnicodeString;
  const ALinkType: UnicodeString): Boolean;
var
  Pos, Len: Integer;
begin
  Result := False;
  if (FEditMemo = nil) or not FEditMemo.Visible or (FEditNodes = nil) or
     (FDoc = nil) then
  begin
    SetStatus('Сначала откройте блок на правку (двойной клик) и выделите текст');
    Exit;
  end;
  Pos := FEditMemo.SelStart;
  Len := FEditMemo.SelLength;
  if Len <= 0 then
  begin
    SetStatus('Выделите текст в редактируемом блоке');
    Exit;
  end;
  FDoc.ApplyInlineStyle(FEditNodes, Pos, Len, ATag, AStyleName, AHref,
    ALinkType);
  RefreshViews;
  Result := True;
end;

function TFb2BlockList.RemoveStyleFromSelection(const ATag: UnicodeString;
  const AStyleName: UnicodeString): Boolean;
var
  Pos, Len: Integer;
begin
  Result := False;
  if (FEditMemo = nil) or not FEditMemo.Visible or (FEditNodes = nil) or
     (FDoc = nil) then
  begin
    SetStatus('Сначала откройте блок на правку (двойной клик) и выделите текст');
    Exit;
  end;
  Pos := FEditMemo.SelStart;
  Len := FEditMemo.SelLength;
  if Len <= 0 then
  begin
    SetStatus('Выделите текст в редактируемом блоке');
    Exit;
  end;
  FDoc.RemoveInlineStyle(FEditNodes, Pos, Len, ATag, AStyleName);
  RefreshViews;
  Result := True;
end;

end.
