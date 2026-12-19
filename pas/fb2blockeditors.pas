unit fb2blockeditors;
{ Диалоги-редакторы сложных блоков FB2 (этап M3): cite/epigraph, poem,
  table, image. Диалоги пишут в TFb2Document; вызывающий оборачивает показ в
  BeginBatch/CommitBatch/RollbackBatch (одна транзакция Undo). }
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Forms, StdCtrls, Grids, Dialogs, Graphics,
  LCLType, LazUTF8,
  fb2_structures, fb2_inline, fb2_edit;

function EditContainerBlock(ADoc: TFb2Document;
  AContainer: TFb2Object): Boolean;
function EditPoemBlock(ADoc: TFb2Document; APoem: TPoem): Boolean;
function EditTableBlock(ADoc: TFb2Document; ATable: TTable): Boolean;
function EditImageBlock(ADoc: TFb2Document; AImage: TImage): Boolean;
function EditCoverBlock(ADoc: TFb2Document): Boolean;

implementation

function NewLabel(AOwner: TComponent; AParent: TWinControl;
  const ACaption: string; ALeft, ATop: Integer): TLabel;
begin
  Result := TLabel.Create(AOwner);
  Result.Parent := AParent;
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Caption := ACaption;
  Result.AutoSize := True;
end;

function NewButton(AOwner: TComponent; AParent: TWinControl;
  const ACaption: string; ALeft, ATop, AWidth: Integer;
  AHandler: TNotifyEvent): TButton;
begin
  Result := TButton.Create(AOwner);
  Result.Parent := AParent;
  Result.SetBounds(ALeft, ATop, AWidth, 26);
  Result.Caption := ACaption;
  Result.AutoSize := False;
  Result.OnClick := AHandler;
end;

function NewMemo(AOwner: TComponent; AParent: TWinControl;
  ALeft, ATop, AWidth, AHeight: Integer): TMemo;
begin
  Result := TMemo.Create(AOwner);
  Result.Parent := AParent;
  Result.SetBounds(ALeft, ATop, AWidth, AHeight);
  Result.WordWrap := True;
  Result.ScrollBars := ssAutoVertical;
  Result.Font.Size := 10;
end;

function ItemCaption(Item: TFb2Object): UnicodeString;
begin
  if Item is TParagraph then
    Result := 'Абзац: ' + InlineText(TParagraph(Item).Content)
  else if Item is TSubtitle then
    Result := 'Подзаголовок: ' + InlineText(TSubtitle(Item).Content)
  else if Item is TEmptyLine then
    Result := '(пустая строка)'
  else if Item is TPoem then
    Result := '[Стихотворение]'
  else if Item is TCite then
    Result := '[Цитата]'
  else if Item is TTable then
    Result := '[Таблица]'
  else if Item is TImage then
    Result := '[Картинка]'
  else if Item is TUnknownBlock then
    Result := '[Неизвестный элемент: ' + TUnknownBlock(Item).TagName + ']'
  else
    Result := '[Блок]';
end;

type
  TfrmFb2ContainerEditor = class(TForm)
  private
    FDoc: TFb2Document;
    FContainer: TFb2Object;
    FUpdating: Boolean;
    FList: TListBox;
    FMemo: TMemo;
    FAuthors: TMemo;
    FListItems: TList;
    FBtnOpen: TButton;
    FBtnAddCite: TButton;
    procedure BuildUi;
    function Items: TFb2ObjectList;
    function CurrentItem: TFb2Object;
    procedure ReloadList(ASelect: Integer);
    procedure ShowItem;
    procedure UpdateButtons;
    procedure ListClick(Sender: TObject);
    procedure MemoChange(Sender: TObject);
    procedure AddP(Sender: TObject);
    procedure AddSub(Sender: TObject);
    procedure AddEmpty(Sender: TObject);
    procedure AddPoem(Sender: TObject);
    procedure AddTable(Sender: TObject);
    procedure AddCite(Sender: TObject);
    procedure OpenItem(Sender: TObject);
    procedure DelClick(Sender: TObject);
    procedure UpClick(Sender: TObject);
    procedure DownClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
  public
    constructor CreateEditor(AOwner: TComponent; ADoc: TFb2Document;
      AContainer: TFb2Object);
    destructor Destroy; override;
  end;

constructor TfrmFb2ContainerEditor.CreateEditor(AOwner: TComponent;
  ADoc: TFb2Document; AContainer: TFb2Object);
var
  Authors: TFb2ObjectList;
  I: Integer;
  S: UnicodeString;
begin
  inherited CreateNew(AOwner);
  FDoc := ADoc;
  FContainer := AContainer;
  FListItems := TList.Create;
  BorderStyle := bsDialog;
  if FContainer is TEpigraph then
    Caption := 'Редактор эпиграфа'
  else
    Caption := 'Редактор цитаты';
  Width := 720;
  Height := 580;
  Position := poScreenCenter;
  BuildUi;
  Authors := ContainerTextAuthors(FContainer);
  S := '';
  if Authors <> nil then
    for I := 0 to Authors.Count - 1 do
      if Authors[I] is TParagraph then
      begin
        if S <> '' then
          S := S + #10;
        S := S + InlineText(TParagraph(Authors[I]).Content);
      end;
  FAuthors.Text := UTF8Encode(S);
  ReloadList(0);
end;

destructor TfrmFb2ContainerEditor.Destroy;
begin
  FreeAndNil(FListItems);
  inherited Destroy;
end;

procedure TfrmFb2ContainerEditor.BuildUi;
var
  W, H, ListH, BtnY: Integer;
  Btn: TButton;
begin
  W := ClientWidth;
  H := ClientHeight;
  NewLabel(Self, Self, 'Элементы (p / subtitle / poem / table):', 8, 8);
  ListH := H - 28 - 70 - 170;
  FList := TListBox.Create(Self);
  FList.Parent := Self;
  FList.SetBounds(8, 28, 220, ListH);
  FList.OnClick := @ListClick;

  BtnY := 28 + ListH + 6;
  NewButton(Self, Self, '+ Абзац', 8, BtnY, 68, @AddP);
  NewButton(Self, Self, '+ Подзаголовок', 80, BtnY, 110, @AddSub);
  NewButton(Self, Self, '+ Пустая строка', 8, BtnY + 30, 100, @AddEmpty);
  NewButton(Self, Self, 'Удалить', 112, BtnY + 30, 58, @DelClick);
  NewButton(Self, Self, '↑', 174, BtnY + 30, 28, @UpClick);
  NewButton(Self, Self, '↓', 204, BtnY + 30, 24, @DownClick);
  NewButton(Self, Self, '+ Стихи', 8, BtnY + 60, 56, @AddPoem);
  NewButton(Self, Self, '+ Табл.', 68, BtnY + 60, 54, @AddTable);
  FBtnAddCite := NewButton(Self, Self, '+ Цитата', 126, BtnY + 60, 62,
    @AddCite);
  FBtnAddCite.Visible := FContainer is TEpigraph;
  FBtnOpen := NewButton(Self, Self, 'Открыть…', 192, BtnY + 60, 64,
    @OpenItem);

  NewLabel(Self, Self, 'Текст выбранного элемента:', 236, 8);
  FMemo := NewMemo(Self, Self, 236, 28, W - 244, ListH);
  FMemo.OnChange := @MemoChange;

  NewLabel(Self, Self, 'Авторы (text-author, по одному в строке):',
    8, BtnY + 92);
  FAuthors := NewMemo(Self, Self, 8, BtnY + 112, W - 16, 72);

  Btn := NewButton(Self, Self, 'OK', W - 190, H - 34, 85, @OkClick);
  Btn.ModalResult := mrNone;
  Btn := NewButton(Self, Self, 'Отмена', W - 100, H - 34, 85, nil);
  Btn.ModalResult := mrCancel;
end;

function TfrmFb2ContainerEditor.Items: TFb2ObjectList;
begin
  Result := ContainerItems(FContainer);
end;

function TfrmFb2ContainerEditor.CurrentItem: TFb2Object;
var
  Idx: Integer;
begin
  Result := nil;
  Idx := FList.ItemIndex;
  if (Idx >= 0) and (Idx < FListItems.Count) then
    Result := TFb2Object(FListItems[Idx]);
end;

procedure TfrmFb2ContainerEditor.ReloadList(ASelect: Integer);
var
  List: TFb2ObjectList;
  I: Integer;
begin
  FUpdating := True;
  try
    FList.Items.BeginUpdate;
    try
      FList.Items.Clear;
      FListItems.Clear;
      List := Items;
      if List <> nil then
        for I := 0 to List.Count - 1 do
        begin
          FListItems.Add(List[I]);
          FList.Items.Add(UTF8Encode(ItemCaption(List[I])));
        end;
    finally
      FList.Items.EndUpdate;
    end;
    if (ASelect < 0) and (FList.Items.Count > 0) then
      ASelect := 0;
    if ASelect >= FList.Items.Count then
      ASelect := FList.Items.Count - 1;
    FList.ItemIndex := ASelect;
  finally
    FUpdating := False;
  end;
  ShowItem;
  UpdateButtons;
end;

procedure TfrmFb2ContainerEditor.ShowItem;
var
  Item: TFb2Object;
begin
  FUpdating := True;
  try
    Item := CurrentItem;
    if Item = nil then
    begin
      FMemo.Text := '';
      FMemo.ReadOnly := True;
      Exit;
    end;
    if Item is TParagraph then
    begin
      FMemo.ReadOnly := False;
      FMemo.Text := UTF8Encode(InlineText(TParagraph(Item).Content));
    end
    else if Item is TSubtitle then
    begin
      FMemo.ReadOnly := False;
      FMemo.Text := UTF8Encode(InlineText(TSubtitle(Item).Content));
    end
    else
    begin
      FMemo.ReadOnly := True;
      FMemo.Text := UTF8Encode(ItemCaption(Item));
    end;
  finally
    FUpdating := False;
  end;
end;

procedure TfrmFb2ContainerEditor.ListClick(Sender: TObject);
begin
  if FUpdating then
    Exit;
  ShowItem;
  UpdateButtons;
end;

procedure TfrmFb2ContainerEditor.UpdateButtons;
var
  Item: TFb2Object;
begin
  Item := CurrentItem;
  if FBtnOpen <> nil then
    FBtnOpen.Enabled := (Item is TPoem) or (Item is TTable) or (Item is TCite);
end;

procedure TfrmFb2ContainerEditor.MemoChange(Sender: TObject);
var
  Item: TFb2Object;
  Idx: Integer;
  S: UnicodeString;
begin
  if FUpdating then
    Exit;
  Item := CurrentItem;
  if Item = nil then
    Exit;
  S := UTF8ToString(FMemo.Text);
  if Item is TParagraph then
    FDoc.SetParagraphText(TParagraph(Item), S)
  else if Item is TSubtitle then
    FDoc.SetSubtitleText(TSubtitle(Item), S)
  else
    Exit;
  Idx := FList.ItemIndex;
  if (Idx >= 0) and (Idx < FList.Items.Count) then
    FList.Items[Idx] := UTF8Encode(ItemCaption(Item));
end;

procedure TfrmFb2ContainerEditor.AddP(Sender: TObject);
var
  Item: TFb2Object;
  List: TFb2ObjectList;
begin
  Item := FDoc.AddContainerBlock(FContainer, 'p', CurrentItem, '');
  if Item = nil then
    Exit;
  List := Items;
  ReloadList(List.IndexOf(Item));
  FMemo.SetFocus;
end;

procedure TfrmFb2ContainerEditor.AddSub(Sender: TObject);
var
  Item: TFb2Object;
  List: TFb2ObjectList;
begin
  Item := FDoc.AddContainerBlock(FContainer, 'subtitle', CurrentItem, '');
  if Item = nil then
    Exit;
  List := Items;
  ReloadList(List.IndexOf(Item));
  FMemo.SetFocus;
end;

procedure TfrmFb2ContainerEditor.AddEmpty(Sender: TObject);
var
  Item: TFb2Object;
  List: TFb2ObjectList;
begin
  Item := FDoc.AddContainerBlock(FContainer, 'empty-line', CurrentItem, '');
  if Item = nil then
    Exit;
  List := Items;
  ReloadList(List.IndexOf(Item));
end;

procedure TfrmFb2ContainerEditor.AddPoem(Sender: TObject);
var
  Item: TFb2Object;
  List: TFb2ObjectList;
begin
  Item := FDoc.AddContainerBlock(FContainer, 'poem', CurrentItem, '');
  if Item = nil then
    Exit;
  List := Items;
  ReloadList(List.IndexOf(Item));
end;

procedure TfrmFb2ContainerEditor.AddTable(Sender: TObject);
var
  Item: TFb2Object;
  List: TFb2ObjectList;
begin
  Item := FDoc.AddContainerBlock(FContainer, 'table', CurrentItem, '');
  if Item = nil then
    Exit;
  List := Items;
  ReloadList(List.IndexOf(Item));
end;

procedure TfrmFb2ContainerEditor.AddCite(Sender: TObject);
var
  Item: TFb2Object;
  List: TFb2ObjectList;
begin
  if not (FContainer is TEpigraph) then
    Exit;
  Item := FDoc.AddContainerBlock(FContainer, 'cite', CurrentItem, '');
  if Item = nil then
    Exit;
  List := Items;
  ReloadList(List.IndexOf(Item));
end;

procedure TfrmFb2ContainerEditor.OpenItem(Sender: TObject);
var
  Item: TFb2Object;
  Idx: Integer;
begin
  Item := CurrentItem;
  if Item = nil then
    Exit;
  Idx := FList.ItemIndex;
  if Item is TPoem then
    EditPoemBlock(FDoc, TPoem(Item))
  else if Item is TTable then
    EditTableBlock(FDoc, TTable(Item))
  else if Item is TCite then
    EditContainerBlock(FDoc, TCite(Item))
  else
    Exit;
  ReloadList(Idx);
end;

procedure TfrmFb2ContainerEditor.DelClick(Sender: TObject);
var
  Item: TFb2Object;
  Idx: Integer;
begin
  Item := CurrentItem;
  if Item = nil then
    Exit;
  Idx := FList.ItemIndex;
  if FDoc.DeleteContainerItem(FContainer, Item) then
  begin
    if Idx >= FListItems.Count - 1 then
      Dec(Idx);
    ReloadList(Idx);
  end;
end;

procedure TfrmFb2ContainerEditor.UpClick(Sender: TObject);
var
  Item: TFb2Object;
  List: TFb2ObjectList;
begin
  Item := CurrentItem;
  if (Item = nil) or not FDoc.MoveContainerItem(FContainer, Item, -1) then
    Exit;
  List := Items;
  ReloadList(List.IndexOf(Item));
end;

procedure TfrmFb2ContainerEditor.DownClick(Sender: TObject);
var
  Item: TFb2Object;
  List: TFb2ObjectList;
begin
  Item := CurrentItem;
  if (Item = nil) or not FDoc.MoveContainerItem(FContainer, Item, 1) then
    Exit;
  List := Items;
  ReloadList(List.IndexOf(Item));
end;

procedure TfrmFb2ContainerEditor.OkClick(Sender: TObject);
begin
  FDoc.SetContainerTextAuthors(FContainer, UTF8ToString(FAuthors.Text));
  ModalResult := mrOk;
end;

function EditContainerBlock(ADoc: TFb2Document;
  AContainer: TFb2Object): Boolean;
var
  F: TfrmFb2ContainerEditor;
begin
  Result := False;
  if (ADoc = nil) or (AContainer = nil) then
    Exit;
  F := TfrmFb2ContainerEditor.CreateEditor(Application, ADoc, AContainer);
  try
    Result := F.ShowModal = mrOk;
  finally
    F.Free;
  end;
end;

type
  TfrmFb2PoemEditor = class(TForm)
  private
    FDoc: TFb2Document;
    FPoem: TPoem;
    FUpdating: Boolean;
    FEditTitle, FEditDate, FEditDateIso: TEdit;
    FEditSubtitle: TEdit;
    FBtnEpigraphs: TButton;
    FList: TListBox;
    FMemo: TMemo;
    FAuthors: TMemo;
    FListItems: TList;
    FCurrentStanza: TStanza;
    procedure BuildUi;
    procedure ReloadStanzas(ASelect: Integer);
    procedure LoadStanzaMemo;
    procedure ListClick(Sender: TObject);
    procedure MemoChange(Sender: TObject);
    procedure SubtitleChange(Sender: TObject);
    procedure EpigraphsClick(Sender: TObject);
    procedure AddStanza(Sender: TObject);
    procedure DelStanza(Sender: TObject);
    procedure UpStanza(Sender: TObject);
    procedure DownStanza(Sender: TObject);
    procedure OkClick(Sender: TObject);
  public
    constructor CreateEditor(AOwner: TComponent; ADoc: TFb2Document;
      APoem: TPoem);
    destructor Destroy; override;
  end;

  TfrmFb2PoemEpigraphs = class(TForm)
  private
    FDoc: TFb2Document;
    FPoem: TPoem;
    FList: TListBox;
    FItems: TList;
    procedure BuildUi;
    procedure Reload(ASelect: Integer);
    function Current: TEpigraph;
    procedure AddClick(Sender: TObject);
    procedure DelClick(Sender: TObject);
    procedure EditClick(Sender: TObject);
    procedure CloseClick(Sender: TObject);
  public
    constructor CreateEditor(AOwner: TComponent; ADoc: TFb2Document;
      APoem: TPoem);
    destructor Destroy; override;
  end;

function TitlePlain(T: TTitle): UnicodeString;
var
  I: Integer;
begin
  Result := '';
  if T = nil then
    Exit;
  for I := 0 to T.Items.Count - 1 do
    if T.Items[I] is TParagraph then
    begin
      if Result <> '' then
        Result := Result + ' ';
      Result := Result + InlineText(TParagraph(T.Items[I]).Content);
    end;
end;

function StanzaCaption(St: TStanza; AIndex: Integer): UnicodeString;
begin
  Result := 'Строфа ' + IntToStr(AIndex + 1);
  if (St <> nil) and (St.Verses.Count > 0) and
     (St.Verses[0] is TParagraph) then
  begin
    Result := Result + ': ' + InlineText(TParagraph(St.Verses[0]).Content);
  end;
end;

constructor TfrmFb2PoemEditor.CreateEditor(AOwner: TComponent;
  ADoc: TFb2Document; APoem: TPoem);
var
  I: Integer;
  S: UnicodeString;
begin
  inherited CreateNew(AOwner);
  FDoc := ADoc;
  FPoem := APoem;
  FListItems := TList.Create;
  BorderStyle := bsDialog;
  Caption := 'Редактор стихотворения';
  Width := 760;
  Height := 620;
  Position := poScreenCenter;
  BuildUi;
  FEditTitle.Text := UTF8Encode(TitlePlain(FPoem.Title));
  FBtnEpigraphs.Caption := 'Эпиграфы (' + IntToStr(FPoem.Epigraphs.Count) + ')…';
  if FPoem.Date <> nil then
  begin
    FEditDate.Text := UTF8Encode(FPoem.Date.Value);
    FEditDateIso.Text := UTF8Encode(FPoem.Date.DateValue);
  end;
  S := '';
  for I := 0 to FPoem.TextAuthor.Count - 1 do
    if FPoem.TextAuthor[I] is TParagraph then
    begin
      if S <> '' then
        S := S + #10;
      S := S + InlineText(TParagraph(FPoem.TextAuthor[I]).Content);
    end;
  FAuthors.Text := UTF8Encode(S);
  ReloadStanzas(0);
end;

destructor TfrmFb2PoemEditor.Destroy;
begin
  FreeAndNil(FListItems);
  inherited Destroy;
end;

procedure TfrmFb2PoemEditor.BuildUi;
var
  W, H, MidH, BtnY: Integer;
  Btn: TButton;
begin
  W := ClientWidth;
  H := ClientHeight;
  NewLabel(Self, Self, 'Заголовок:', 8, 8);
  FEditTitle := TEdit.Create(Self);
  FEditTitle.Parent := Self;
  FEditTitle.SetBounds(8, 26, W - 256, 24);
  FBtnEpigraphs := NewButton(Self, Self, 'Эпиграфы…', W - 240, 26, 232,
    @EpigraphsClick);

  MidH := H - 84 - 220;
  NewLabel(Self, Self, 'Строфы:', 8, 86);
  FList := TListBox.Create(Self);
  FList.Parent := Self;
  FList.SetBounds(8, 106, 200, MidH - 22);
  FList.OnClick := @ListClick;

  NewLabel(Self, Self, 'Подзаголовок строфы:', 216, 86);
  FEditSubtitle := TEdit.Create(Self);
  FEditSubtitle.Parent := Self;
  FEditSubtitle.SetBounds(216, 104, W - 224, 24);
  FEditSubtitle.OnChange := @SubtitleChange;

  NewLabel(Self, Self, 'Строки строфы (одна строка — один стих):', 216, 132);
  FMemo := NewMemo(Self, Self, 216, 150, W - 224, MidH - 66);
  FMemo.OnChange := @MemoChange;

  BtnY := 106 + (MidH - 22) + 6;
  NewButton(Self, Self, '+ Строфа', 8, BtnY, 78, @AddStanza);
  NewButton(Self, Self, 'Удалить', 90, BtnY, 56, @DelStanza);
  NewButton(Self, Self, '↑', 150, BtnY, 26, @UpStanza);
  NewButton(Self, Self, '↓', 180, BtnY, 26, @DownStanza);

  NewLabel(Self, Self, 'Авторы (text-author, по одному в строке):',
    8, H - 184);
  FAuthors := NewMemo(Self, Self, 8, H - 164, W - 16, 62);

  NewLabel(Self, Self, 'Дата:', 8, H - 90);
  FEditDate := TEdit.Create(Self);
  FEditDate.Parent := Self;
  FEditDate.SetBounds(54, H - 94, 230, 24);
  NewLabel(Self, Self, 'ISO (value):', 300, H - 90);
  FEditDateIso := TEdit.Create(Self);
  FEditDateIso.Parent := Self;
  FEditDateIso.SetBounds(340, H - 94, 170, 24);

  Btn := NewButton(Self, Self, 'OK', W - 190, H - 34, 85, @OkClick);
  Btn.ModalResult := mrNone;
  Btn := NewButton(Self, Self, 'Отмена', W - 100, H - 34, 85, nil);
  Btn.ModalResult := mrCancel;
end;

procedure TfrmFb2PoemEditor.ReloadStanzas(ASelect: Integer);
var
  I: Integer;
  Item: TFb2Object;
begin
  FUpdating := True;
  try
    FList.Items.BeginUpdate;
    try
      FList.Items.Clear;
      FListItems.Clear;
      for I := 0 to FPoem.Items.Count - 1 do
      begin
        Item := FPoem.Items[I];
        if Item is TStanza then
        begin
          FListItems.Add(Item);
          FList.Items.Add(UTF8Encode(StanzaCaption(TStanza(Item),
            FListItems.Count - 1)));
        end;
      end;
    finally
      FList.Items.EndUpdate;
    end;
    if (ASelect < 0) and (FList.Items.Count > 0) then
      ASelect := 0;
    if ASelect >= FList.Items.Count then
      ASelect := FList.Items.Count - 1;
    FList.ItemIndex := ASelect;
  finally
    FUpdating := False;
  end;
  LoadStanzaMemo;
end;

procedure TfrmFb2PoemEditor.LoadStanzaMemo;
var
  Idx, I: Integer;
  S: UnicodeString;
begin
  FUpdating := True;
  try
    FCurrentStanza := nil;
    Idx := FList.ItemIndex;
    if (Idx >= 0) and (Idx < FListItems.Count) then
      FCurrentStanza := TStanza(FListItems[Idx]);
    if FCurrentStanza = nil then
    begin
      FMemo.Text := '';
      FMemo.ReadOnly := True;
      FEditSubtitle.Text := '';
      FEditSubtitle.Enabled := False;
      Exit;
    end;
    FMemo.ReadOnly := False;
    FEditSubtitle.Enabled := True;
    if FCurrentStanza.Subtitle <> nil then
      FEditSubtitle.Text := UTF8Encode(InlineText(FCurrentStanza.Subtitle.Content))
    else
      FEditSubtitle.Text := '';
    S := '';
    for I := 0 to FCurrentStanza.Verses.Count - 1 do
      if FCurrentStanza.Verses[I] is TParagraph then
      begin
        if I > 0 then
          S := S + #10;
        S := S + InlineText(TParagraph(FCurrentStanza.Verses[I]).Content);
      end;
    FMemo.Text := UTF8Encode(S);
  finally
    FUpdating := False;
  end;
end;

procedure TfrmFb2PoemEditor.ListClick(Sender: TObject);
begin
  if FUpdating then
    Exit;
  LoadStanzaMemo;
end;

procedure TfrmFb2PoemEditor.MemoChange(Sender: TObject);
var
  Idx: Integer;
begin
  if FUpdating or (FCurrentStanza = nil) then
    Exit;
  FDoc.SetStanzaVerses(FCurrentStanza, UTF8ToString(FMemo.Text));
  Idx := FList.ItemIndex;
  if (Idx >= 0) and (Idx < FList.Items.Count) then
    FList.Items[Idx] := UTF8Encode(StanzaCaption(FCurrentStanza, Idx));
end;

procedure TfrmFb2PoemEditor.SubtitleChange(Sender: TObject);
var
  S: UnicodeString;
begin
  if FUpdating or (FCurrentStanza = nil) then
    Exit;
  S := UTF8ToString(FEditSubtitle.Text);
  if S = '' then
  begin
    if FCurrentStanza.Subtitle <> nil then
      FDoc.DeleteContainerItem(FCurrentStanza, FCurrentStanza.Subtitle);
  end
  else if FCurrentStanza.Subtitle = nil then
    FDoc.AddContainerBlock(FCurrentStanza, 'subtitle', nil, S)
  else
    FDoc.SetSubtitleText(FCurrentStanza.Subtitle, S);
end;

procedure TfrmFb2PoemEditor.EpigraphsClick(Sender: TObject);
var
  F: TfrmFb2PoemEpigraphs;
begin
  F := TfrmFb2PoemEpigraphs.CreateEditor(Application, FDoc, FPoem);
  try
    F.ShowModal;
  finally
    F.Free;
  end;
  FBtnEpigraphs.Caption := 'Эпиграфы (' + IntToStr(FPoem.Epigraphs.Count) + ')…';
end;

procedure TfrmFb2PoemEditor.AddStanza(Sender: TObject);
var
  Item: TFb2Object;
begin
  Item := FDoc.AddContainerBlock(FPoem, 'stanza', nil, '');
  if Item = nil then
    Exit;
  ReloadStanzas(ContainerItems(FPoem).IndexOf(Item));
  FMemo.SetFocus;
end;

procedure TfrmFb2PoemEditor.DelStanza(Sender: TObject);
var
  Idx: Integer;
begin
  if FCurrentStanza = nil then
    Exit;
  Idx := FList.ItemIndex;
  if FDoc.DeleteContainerItem(FPoem, FCurrentStanza) then
  begin
    if Idx >= FListItems.Count - 1 then
      Dec(Idx);
    ReloadStanzas(Idx);
  end;
end;

procedure TfrmFb2PoemEditor.UpStanza(Sender: TObject);
begin
  if (FCurrentStanza = nil) or
     not FDoc.MoveContainerItem(FPoem, FCurrentStanza, -1) then
    Exit;
  ReloadStanzas(ContainerItems(FPoem).IndexOf(FCurrentStanza));
end;

procedure TfrmFb2PoemEditor.DownStanza(Sender: TObject);
begin
  if (FCurrentStanza = nil) or
     not FDoc.MoveContainerItem(FPoem, FCurrentStanza, 1) then
    Exit;
  ReloadStanzas(ContainerItems(FPoem).IndexOf(FCurrentStanza));
end;

procedure TfrmFb2PoemEditor.OkClick(Sender: TObject);
begin
  if FCurrentStanza <> nil then
    FDoc.SetStanzaVerses(FCurrentStanza, UTF8ToString(FMemo.Text));
  FDoc.SetPoemTitle(FPoem, UTF8ToString(FEditTitle.Text));
  FDoc.SetPoemDate(FPoem, UTF8ToString(FEditDate.Text),
    UTF8ToString(FEditDateIso.Text));
  FDoc.SetContainerTextAuthors(FPoem, UTF8ToString(FAuthors.Text));
  ModalResult := mrOk;
end;

function EditPoemBlock(ADoc: TFb2Document; APoem: TPoem): Boolean;
var
  F: TfrmFb2PoemEditor;
begin
  Result := False;
  if (ADoc = nil) or (APoem = nil) then
    Exit;
  F := TfrmFb2PoemEditor.CreateEditor(Application, ADoc, APoem);
  try
    Result := F.ShowModal = mrOk;
  finally
    F.Free;
  end;
end;

constructor TfrmFb2PoemEpigraphs.CreateEditor(AOwner: TComponent;
  ADoc: TFb2Document; APoem: TPoem);
begin
  inherited CreateNew(AOwner);
  FDoc := ADoc;
  FPoem := APoem;
  FItems := TList.Create;
  BorderStyle := bsDialog;
  Caption := 'Эпиграфы стихотворения';
  Width := 520;
  Height := 340;
  Position := poScreenCenter;
  BuildUi;
  Reload(0);
end;

destructor TfrmFb2PoemEpigraphs.Destroy;
begin
  FreeAndNil(FItems);
  inherited Destroy;
end;

procedure TfrmFb2PoemEpigraphs.BuildUi;
var
  W, H: Integer;
  Btn: TButton;
begin
  W := ClientWidth;
  H := ClientHeight;
  FList := TListBox.Create(Self);
  FList.Parent := Self;
  FList.SetBounds(8, 8, W - 16, H - 70);

  Btn := NewButton(Self, Self, '+ Эпиграф', 8, H - 52, 100, @AddClick);
  Btn := NewButton(Self, Self, 'Редактировать…', 114, H - 52, 120,
    @EditClick);
  Btn := NewButton(Self, Self, 'Удалить', 240, H - 52, 80, @DelClick);
  Btn := NewButton(Self, Self, 'Готово', W - 100, H - 52, 92,
    @CloseClick);
  Btn.ModalResult := mrOk;
end;

procedure TfrmFb2PoemEpigraphs.Reload(ASelect: Integer);
var
  I: Integer;
begin
  FList.Items.BeginUpdate;
  try
    FList.Items.Clear;
    FItems.Clear;
    for I := 0 to FPoem.Epigraphs.Count - 1 do
      if FPoem.Epigraphs[I] is TEpigraph then
      begin
        FItems.Add(FPoem.Epigraphs[I]);
        FList.Items.Add(UTF8Encode(ItemCaption(FPoem.Epigraphs[I])));
      end;
  finally
    FList.Items.EndUpdate;
  end;
  if (ASelect < 0) and (FList.Items.Count > 0) then
    ASelect := 0;
  if ASelect >= FList.Items.Count then
    ASelect := FList.Items.Count - 1;
  FList.ItemIndex := ASelect;
end;

function TfrmFb2PoemEpigraphs.Current: TEpigraph;
var
  Idx: Integer;
begin
  Result := nil;
  Idx := FList.ItemIndex;
  if (Idx >= 0) and (Idx < FItems.Count) then
    Result := TEpigraph(FItems[Idx]);
end;

procedure TfrmFb2PoemEpigraphs.AddClick(Sender: TObject);
var
  Item: TFb2Object;
begin
  Item := FDoc.AddContainerBlock(FPoem, 'epigraph', nil, '');
  if Item = nil then
    Exit;
  Reload(FPoem.Epigraphs.IndexOf(Item));
  EditContainerBlock(FDoc, Item);
  Reload(FPoem.Epigraphs.IndexOf(Item));
end;

procedure TfrmFb2PoemEpigraphs.DelClick(Sender: TObject);
var
  E: TEpigraph;
  Idx: Integer;
begin
  E := Current;
  if E = nil then
    Exit;
  Idx := FList.ItemIndex;
  if FDoc.DeleteContainerItem(FPoem, E) then
  begin
    if Idx >= FList.Items.Count - 1 then
      Dec(Idx);
    Reload(Idx);
  end;
end;

procedure TfrmFb2PoemEpigraphs.EditClick(Sender: TObject);
var
  E: TEpigraph;
  Idx: Integer;
begin
  E := Current;
  if E = nil then
    Exit;
  Idx := FList.ItemIndex;
  EditContainerBlock(FDoc, E);
  Reload(Idx);
end;

procedure TfrmFb2PoemEpigraphs.CloseClick(Sender: TObject);
begin
  ModalResult := mrOk;
end;

type
  TfrmFb2TableEditor = class(TForm)
  private
    FDoc: TFb2Document;
    FTable: TTable;
    FGrid: TStringGrid;
    FChkHeader: TCheckBox;
    FOrigRows, FOrigCols: Integer;
    procedure BuildUi;
    procedure LoadGrid;
    procedure AddRowClick(Sender: TObject);
    procedure DelRowClick(Sender: TObject);
    procedure AddColClick(Sender: TObject);
    procedure DelColClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
  public
    constructor CreateEditor(AOwner: TComponent; ADoc: TFb2Document;
      ATable: TTable);
  end;

constructor TfrmFb2TableEditor.CreateEditor(AOwner: TComponent;
  ADoc: TFb2Document; ATable: TTable);
begin
  inherited CreateNew(AOwner);
  FDoc := ADoc;
  FTable := ATable;
  BorderStyle := bsDialog;
  Caption := 'Редактор таблицы';
  Width := 720;
  Height := 560;
  Position := poScreenCenter;
  BuildUi;
  LoadGrid;
end;

procedure TfrmFb2TableEditor.BuildUi;
var
  W, H, GridH, Y: Integer;
  Btn: TButton;
begin
  W := ClientWidth;
  H := ClientHeight;
  GridH := H - 16 - 40 - 40;
  FGrid := TStringGrid.Create(Self);
  FGrid.Parent := Self;
  FGrid.SetBounds(8, 8, W - 16, GridH);
  FGrid.Options := FGrid.Options + [goEditing, goTabs, goVertLine,
    goHorzLine, goRangeSelect];
  FGrid.FixedRows := 0;
  FGrid.FixedCols := 0;
  FGrid.AutoEdit := True;
  FGrid.DefaultRowHeight := 26;
  FGrid.DefaultColWidth := 100;
  FGrid.RowCount := 1;
  FGrid.ColCount := 1;
  FGrid.ScrollBars := ssAutoBoth;

  Y := 8 + GridH + 8;
  NewButton(Self, Self, '+ Строка', 8, Y, 72, @AddRowClick);
  NewButton(Self, Self, '− Строка', 84, Y, 72, @DelRowClick);
  NewButton(Self, Self, '+ Столбец', 160, Y, 82, @AddColClick);
  NewButton(Self, Self, '− Столбец', 246, Y, 82, @DelColClick);
  FChkHeader := TCheckBox.Create(Self);
  FChkHeader.Parent := Self;
  FChkHeader.SetBounds(340, Y + 4, 250, 22);
  FChkHeader.Caption := 'Первая строка — заголовки (th)';

  Btn := NewButton(Self, Self, 'OK', W - 190, H - 34, 85, @OkClick);
  Btn.ModalResult := mrNone;
  Btn := NewButton(Self, Self, 'Отмена', W - 100, H - 34, 85, nil);
  Btn.ModalResult := mrCancel;
end;

procedure TfrmFb2TableEditor.LoadGrid;
var
  R, C, Rows, Cols: Integer;
  Row: TTableRow;
  Cell: TTableCell;
  AllHeader, HasCells: Boolean;
begin
  Rows := FTable.Rows.Count;
  if Rows < 1 then
    Rows := 1;
  Cols := 0;
  for R := 0 to FTable.Rows.Count - 1 do
    if FTable.Rows[R] is TTableRow then
      if TTableRow(FTable.Rows[R]).Cells.Count > Cols then
        Cols := TTableRow(FTable.Rows[R]).Cells.Count;
  if Cols < 1 then
    Cols := 1;
  FGrid.RowCount := Rows;
  FGrid.ColCount := Cols;
  FOrigRows := Rows;
  FOrigCols := Cols;
  for R := 0 to Rows - 1 do
    for C := 0 to Cols - 1 do
      FGrid.Cells[C, R] := '';
  AllHeader := True;
  HasCells := False;
  for R := 0 to FTable.Rows.Count - 1 do
    if FTable.Rows[R] is TTableRow then
    begin
      Row := TTableRow(FTable.Rows[R]);
      for C := 0 to Row.Cells.Count - 1 do
        if Row.Cells[C] is TTableCell then
        begin
          Cell := TTableCell(Row.Cells[C]);
          if (R < FGrid.RowCount) and (C < FGrid.ColCount) then
            FGrid.Cells[C, R] := UTF8Encode(InlineText(Cell.Children));
          if R = 0 then
          begin
            HasCells := True;
            if not Cell.IsHeader then
              AllHeader := False;
          end;
        end;
    end;
  FChkHeader.Checked := HasCells and AllHeader;
  if FGrid.RowCount > 0 then
    FGrid.Col := 0;
  if FGrid.ColCount > 0 then
    FGrid.Row := 0;
end;

procedure TfrmFb2TableEditor.AddRowClick(Sender: TObject);
begin
  FGrid.RowCount := FGrid.RowCount + 1;
end;

procedure TfrmFb2TableEditor.DelRowClick(Sender: TObject);
begin
  if FGrid.RowCount > 1 then
    FGrid.RowCount := FGrid.RowCount - 1;
end;

procedure TfrmFb2TableEditor.AddColClick(Sender: TObject);
begin
  FGrid.ColCount := FGrid.ColCount + 1;
end;

procedure TfrmFb2TableEditor.DelColClick(Sender: TObject);
begin
  if FGrid.ColCount > 1 then
    FGrid.ColCount := FGrid.ColCount - 1;
end;

procedure TfrmFb2TableEditor.OkClick(Sender: TObject);
var
  R, C: Integer;
  Row: TTableRow;
  Cell: TTableCell;
begin
  FGrid.SetFocus;
  { Размер меняем только если пользователь его изменил: иначе сохраняем
    исходное число ячеек в строках (colspan/rowspan не ломаются). }
  if (FGrid.RowCount <> FOrigRows) or (FGrid.ColCount <> FOrigCols) then
    FDoc.SetTableSize(FTable, FGrid.RowCount, FGrid.ColCount);
  for R := 0 to FGrid.RowCount - 1 do
    if (R < FTable.Rows.Count) and (FTable.Rows[R] is TTableRow) then
    begin
      Row := TTableRow(FTable.Rows[R]);
      for C := 0 to FGrid.ColCount - 1 do
        if (C < Row.Cells.Count) and (Row.Cells[C] is TTableCell) then
        begin
          Cell := TTableCell(Row.Cells[C]);
          FDoc.SetTableCellText(Cell, UTF8ToString(FGrid.Cells[C, R]));
        end;
    end;
  FDoc.SetTableHeaderRow(FTable, FChkHeader.Checked);
  ModalResult := mrOk;
end;

function EditTableBlock(ADoc: TFb2Document; ATable: TTable): Boolean;
var
  F: TfrmFb2TableEditor;
begin
  Result := False;
  if (ADoc = nil) or (ATable = nil) then
    Exit;
  F := TfrmFb2TableEditor.CreateEditor(Application, ADoc, ATable);
  try
    Result := F.ShowModal = mrOk;
  finally
    F.Free;
  end;
end;

type
  TfrmFb2ImageEditor = class(TForm)
  private
    FDoc: TFb2Document;
    FImage: TImage;
    FCombo: TComboBox;
    FEditAlt, FEditTitle: TEdit;
    FStatus: TLabel;
    procedure BuildUi;
    procedure LoadBinaries;
    procedure FromFileClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
  public
    constructor CreateEditor(AOwner: TComponent; ADoc: TFb2Document;
      AImage: TImage);
  end;

constructor TfrmFb2ImageEditor.CreateEditor(AOwner: TComponent;
  ADoc: TFb2Document; AImage: TImage);
begin
  inherited CreateNew(AOwner);
  FDoc := ADoc;
  FImage := AImage;
  BorderStyle := bsDialog;
  Caption := 'Редактор картинки';
  Width := 560;
  Height := 340;
  Position := poScreenCenter;
  BuildUi;
  LoadBinaries;
  FCombo.Text := UTF8Encode(FImage.Href);
  FEditAlt.Text := UTF8Encode(FImage.Alt);
  FEditTitle.Text := UTF8Encode(FImage.Title);
end;

procedure TfrmFb2ImageEditor.BuildUi;
var
  W, H: Integer;
  Btn: TButton;
begin
  W := ClientWidth;
  H := ClientHeight;
  NewLabel(Self, Self, 'Href (обычно #id бинарника; можно выбрать из списка):',
    8, 8);
  FCombo := TComboBox.Create(Self);
  FCombo.Parent := Self;
  FCombo.SetBounds(8, 28, W - 16, 24);
  NewButton(Self, Self, 'Из файла…', 8, 60, 110, @FromFileClick);

  NewLabel(Self, Self, 'Alt:', 8, 98);
  FEditAlt := TEdit.Create(Self);
  FEditAlt.Parent := Self;
  FEditAlt.SetBounds(8, 118, W - 16, 24);
  NewLabel(Self, Self, 'Title:', 8, 150);
  FEditTitle := TEdit.Create(Self);
  FEditTitle.Parent := Self;
  FEditTitle.SetBounds(8, 170, W - 16, 24);

  FStatus := NewLabel(Self, Self, '', 8, H - 80);

  Btn := NewButton(Self, Self, 'OK', W - 190, H - 34, 85, @OkClick);
  Btn.ModalResult := mrNone;
  Btn := NewButton(Self, Self, 'Отмена', W - 100, H - 34, 85, nil);
  Btn.ModalResult := mrCancel;
end;

procedure TfrmFb2ImageEditor.LoadBinaries;
var
  I: Integer;
begin
  FCombo.Items.BeginUpdate;
  try
    FCombo.Items.Clear;
    if (FDoc <> nil) and (FDoc.Book <> nil) then
      for I := 0 to FDoc.Book.Binaries.Count - 1 do
        if FDoc.Book.Binaries[I] is TBinary then
          FCombo.Items.Add(UTF8Encode('#' + TBinary(FDoc.Book.Binaries[I]).Id));
  finally
    FCombo.Items.EndUpdate;
  end;
end;

procedure TfrmFb2ImageEditor.FromFileClick(Sender: TObject);
var
  D: TOpenDialog;
  Href, BinId: UnicodeString;
begin
  D := TOpenDialog.Create(Self);
  try
    D.Filter := 'Изображения|*.png;*.jpg;*.jpeg;*.gif;*.bmp;*.webp;*.svg|' +
      'Все файлы (*.*)|*.*';
    D.Options := D.Options + [ofFileMustExist];
    if not D.Execute then
      Exit;
    if FDoc.AddImageFromFile(UTF8ToString(D.FileName), Href, BinId) then
    begin
      LoadBinaries;
      FCombo.Text := UTF8Encode(Href);
      FStatus.Caption := UTF8Encode('Добавлен binary: ' + BinId);
    end
    else
      FStatus.Caption := 'Не удалось прочитать файл изображения';
  finally
    D.Free;
  end;
end;

procedure TfrmFb2ImageEditor.OkClick(Sender: TObject);
begin
  FDoc.SetImageAttrs(FImage, UTF8ToString(FCombo.Text),
    UTF8ToString(FEditAlt.Text), UTF8ToString(FEditTitle.Text));
  ModalResult := mrOk;
end;

function EditImageBlock(ADoc: TFb2Document; AImage: TImage): Boolean;
var
  F: TfrmFb2ImageEditor;
begin
  Result := False;
  if (ADoc = nil) or (AImage = nil) then
    Exit;
  F := TfrmFb2ImageEditor.CreateEditor(Application, ADoc, AImage);
  try
    Result := F.ShowModal = mrOk;
  finally
    F.Free;
  end;
end;

type
  TfrmFb2CoverEditor = class(TForm)
  private
    FDoc: TFb2Document;
    FCombo: TComboBox;
    FEditAlt: TEdit;
    FStatus: TLabel;
    procedure BuildUi;
    procedure LoadBinaries;
    procedure FromFileClick(Sender: TObject);
    procedure ClearClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
  public
    constructor CreateEditor(AOwner: TComponent; ADoc: TFb2Document);
  end;

constructor TfrmFb2CoverEditor.CreateEditor(AOwner: TComponent;
  ADoc: TFb2Document);
var
  TI: TTitleInfo;
  Img: TInlineImage;
begin
  inherited CreateNew(AOwner);
  FDoc := ADoc;
  BorderStyle := bsDialog;
  Caption := 'Обложка книги';
  Width := 540;
  Height := 280;
  Position := poScreenCenter;
  BuildUi;
  LoadBinaries;
  if (FDoc.Book <> nil) and (FDoc.Book.Description <> nil) and
     (FDoc.Book.Description.TitleInfo <> nil) then
  begin
    TI := FDoc.Book.Description.TitleInfo;
    if (TI.Coverpage <> nil) and (TI.Coverpage.Images.Count > 0) and
       (TI.Coverpage.Images[0] is TInlineImage) then
    begin
      Img := TInlineImage(TI.Coverpage.Images[0]);
      FCombo.Text := UTF8Encode(Img.Href);
      FEditAlt.Text := UTF8Encode(Img.Alt);
    end;
  end;
end;

procedure TfrmFb2CoverEditor.BuildUi;
var
  W, H: Integer;
  Btn: TButton;
begin
  W := ClientWidth;
  H := ClientHeight;
  NewLabel(Self, Self, 'Обложка (href #id бинарника; пусто — без обложки):',
    8, 8);
  FCombo := TComboBox.Create(Self);
  FCombo.Parent := Self;
  FCombo.SetBounds(8, 28, W - 16, 24);
  NewButton(Self, Self, 'Из файла…', 8, 60, 110, @FromFileClick);
  NewButton(Self, Self, 'Убрать обложку', 124, 60, 130, @ClearClick);

  NewLabel(Self, Self, 'Alt:', 8, 98);
  FEditAlt := TEdit.Create(Self);
  FEditAlt.Parent := Self;
  FEditAlt.SetBounds(8, 118, W - 16, 24);
  FStatus := NewLabel(Self, Self, '', 8, H - 76);

  Btn := NewButton(Self, Self, 'OK', W - 190, H - 34, 85, @OkClick);
  Btn.ModalResult := mrNone;
  Btn := NewButton(Self, Self, 'Отмена', W - 100, H - 34, 85, nil);
  Btn.ModalResult := mrCancel;
end;

procedure TfrmFb2CoverEditor.LoadBinaries;
var
  I: Integer;
begin
  FCombo.Items.BeginUpdate;
  try
    FCombo.Items.Clear;
    if (FDoc <> nil) and (FDoc.Book <> nil) then
      for I := 0 to FDoc.Book.Binaries.Count - 1 do
        if FDoc.Book.Binaries[I] is TBinary then
          FCombo.Items.Add(UTF8Encode('#' + TBinary(FDoc.Book.Binaries[I]).Id));
  finally
    FCombo.Items.EndUpdate;
  end;
end;

procedure TfrmFb2CoverEditor.FromFileClick(Sender: TObject);
var
  D: TOpenDialog;
  Href, BinId: UnicodeString;
begin
  D := TOpenDialog.Create(Self);
  try
    D.Filter := 'Изображения|*.png;*.jpg;*.jpeg;*.gif;*.bmp;*.webp;*.svg|' +
      'Все файлы (*.*)|*.*';
    D.Options := D.Options + [ofFileMustExist];
    if not D.Execute then
      Exit;
    if FDoc.AddImageFromFile(UTF8ToString(D.FileName), Href, BinId) then
    begin
      LoadBinaries;
      FCombo.Text := UTF8Encode(Href);
      FStatus.Caption := UTF8Encode('Добавлен binary: ' + BinId);
    end
    else
      FStatus.Caption := 'Не удалось прочитать файл изображения';
  finally
    D.Free;
  end;
end;

procedure TfrmFb2CoverEditor.ClearClick(Sender: TObject);
begin
  FCombo.Text := '';
  FEditAlt.Text := '';
  FStatus.Caption := 'Обложка будет удалена после OK';
end;

procedure TfrmFb2CoverEditor.OkClick(Sender: TObject);
var
  Href: UnicodeString;
begin
  Href := Trim(UTF8ToString(FCombo.Text));
  FDoc.SetCoverImage(Href, UTF8ToString(FEditAlt.Text));
  ModalResult := mrOk;
end;

function EditCoverBlock(ADoc: TFb2Document): Boolean;
var
  F: TfrmFb2CoverEditor;
begin
  Result := False;
  if (ADoc = nil) or (ADoc.Book = nil) then
    Exit;
  F := TfrmFb2CoverEditor.CreateEditor(Application, ADoc);
  try
    Result := F.ShowModal = mrOk;
  finally
    F.Free;
  end;
end;

end.