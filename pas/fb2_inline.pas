unit fb2_inline;
{ Работа с inline-содержимым FB2 (mixed-контент абзацев, заголовков, стихов,
  ячеек таблиц и т. п.): плоский текст и правка по диапазонам с сохранением
  разметки.

  Смещения — в символах плоского текста (0-based). Inline-картинка (<image>)
  занимает один символ-заместитель INLINE_IMAGE_CHAR (#$FFFC); текстовые
  узлы — TStyleNode с Tag = TEXT_NODE_NAME.

  Операции:
    * InlineSetText — заменить текст блока (общий префикс/суффикс не трогаются,
      поэтому стили вне изменённого фрагмента сохраняются; вставка внутри
      стилевого узла остаётся в этом стиле);
    * InlineReplaceRange / InlineInsertText / InlineDeleteRange — правка
      диапазона;
    * InlineApplyStyle — обернуть диапазон в стиль (strong/emphasis/style/a/…);
    * InlineRemoveStyle — снять стиль с диапазона (разрезая стилевые узлы по
      границам диапазона; стиль вне диапазона остаётся). }
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  SysUtils, fb2_structures;

const
  { Заместитель inline-картинки в плоском тексте. }
  INLINE_IMAGE_CHAR = #$FFFC;

{ Длина плоского текста (inline-картинка = 1 символ). }
function InlineLength(Nodes: TFb2ObjectList): Integer;
{ Плоский текст: текстовые узлы и содержимое стилей; <image> -> INLINE_IMAGE_CHAR. }
function InlineText(Nodes: TFb2ObjectList): UnicodeString;

{ Вставить текст в позицию Pos (внутри стилевого узла — с сохранением стиля). }
procedure InlineInsertText(Nodes: TFb2ObjectList; Pos: Integer;
  const Text: UnicodeString);
{ Удалить Len символов начиная с Pos (пустые стилевые узлы убираются). }
procedure InlineDeleteRange(Nodes: TFb2ObjectList; Pos, Len: Integer);
{ Заменить диапазон [Pos, Pos+DelLen) на Text. }
procedure InlineReplaceRange(Nodes: TFb2ObjectList; Pos, DelLen: Integer;
  const Text: UnicodeString);
{ Заменить весь текст блока (общий префикс/суффикс сохраняют стили). }
procedure InlineSetText(Nodes: TFb2ObjectList; const NewText: UnicodeString);

{ Обернуть диапазон в стилевой узел ATag. AStyleName — для <style>,
  AHref/ALinkType/AXlinkType — для <a>, ALang — xml:lang (если нужен). }
procedure InlineApplyStyle(Nodes: TFb2ObjectList; Pos, Len: Integer;
  const ATag: UnicodeString; const AStyleName: UnicodeString = '';
  const AHref: UnicodeString = ''; const ALinkType: UnicodeString = '';
  const AXlinkType: UnicodeString = ''; const ALang: UnicodeString = '');
{ Снять стиль ATag с диапазона (AStyleName сужает <style> до конкретного имени). }
procedure InlineRemoveStyle(Nodes: TFb2ObjectList; Pos, Len: Integer;
  const ATag: UnicodeString; const AStyleName: UnicodeString = '');
{ Узел разметки, содержащий позицию Pos (0-based в плоском тексте): текст,
  стиль или image; nil — позиция вне диапазона. }
function InlineNodeAt(Nodes: TFb2ObjectList; Pos: Integer): TStyleNode;

implementation

function IsTextNode(Node: TFb2Object): Boolean; inline;
begin
  Result := (Node is TStyleNode) and
    (TStyleNode(Node).Tag = TEXT_NODE_NAME);
end;

function IsImageNode(Node: TFb2Object): Boolean; inline;
begin
  Result := (Node is TStyleNode) and (TStyleNode(Node).Tag = 'image');
end;

function MakeTextNode(const S: UnicodeString): TStyleNode;
begin
  Result := TStyleNode.Create(TEXT_NODE_NAME, S);
end;

function NodeLength(Node: TFb2Object): Integer;
var
  SN: TStyleNode;
begin
  Result := 0;
  if not (Node is TStyleNode) then
    Exit;
  SN := TStyleNode(Node);
  if SN.Tag = TEXT_NODE_NAME then
    Result := Length(SN.Text)
  else if SN.Tag = 'image' then
    Result := 1
  else if SN.Children <> nil then
    Result := InlineLength(SN.Children);
end;

function InlineNodeAt(Nodes: TFb2ObjectList; Pos: Integer): TStyleNode;
var
  I, L: Integer;
  SN, Sub: TStyleNode;
begin
  Result := nil;
  if (Nodes = nil) or (Pos < 0) then
    Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    if not (Nodes[I] is TStyleNode) then
      Continue;
    SN := TStyleNode(Nodes[I]);
    if SN.Tag = TEXT_NODE_NAME then
    begin
      L := Length(SN.Text);
      if Pos < L then
        Exit(SN);
      Dec(Pos, L);
    end
    else if SN.Tag = 'image' then
    begin
      if Pos < 1 then
        Exit(SN);
      Dec(Pos, 1);
    end
    else
    begin
      L := InlineLength(SN.Children);
      if Pos < L then
      begin
        Sub := InlineNodeAt(SN.Children, Pos);
        if Sub <> nil then
          Exit(Sub);
        Exit(SN);
      end;
      Dec(Pos, L);
    end;
  end;
end;

function InlineLength(Nodes: TFb2ObjectList): Integer;
var
  I: Integer;
begin
  Result := 0;
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
    Inc(Result, NodeLength(Nodes[I]));
end;

function InlineText(Nodes: TFb2ObjectList): UnicodeString;
var
  I: Integer;
  SN: TStyleNode;
begin
  Result := '';
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    if not (Nodes[I] is TStyleNode) then
      Continue;
    SN := TStyleNode(Nodes[I]);
    if SN.Tag = TEXT_NODE_NAME then
      Result := Result + SN.Text
    else if SN.Tag = 'image' then
      Result := Result + INLINE_IMAGE_CHAR
    else
      Result := Result + InlineText(SN.Children);
  end;
end;

{ ===================== Вставка и удаление ===================== }

procedure InlineInsertText(Nodes: TFb2ObjectList; Pos: Integer;
  const Text: UnicodeString);
var
  I, Offset, NodeStart, NodeEnd, NodeLen, LocalPos: Integer;
  Node: TStyleNode;
  Prefix, Suffix: UnicodeString;
begin
  if (Nodes = nil) or (Text = '') then
    Exit;
  if Pos < 0 then
    Pos := 0;
  Offset := 0;
  I := 0;
  while I < Nodes.Count do
  begin
    if not (Nodes[I] is TStyleNode) then
    begin
      Inc(I);
      Continue;
    end;
    Node := TStyleNode(Nodes[I]);
    NodeLen := NodeLength(Node);
    NodeStart := Offset;
    NodeEnd := Offset + NodeLen;
    if NodeStart >= Pos then
    begin
      Nodes.Insert(I, MakeTextNode(Text));
      Exit;
    end;
    if Pos < NodeEnd then
    begin
      if Node.Tag = TEXT_NODE_NAME then
      begin
        LocalPos := Pos - NodeStart;
        Prefix := Copy(Node.Text, 1, LocalPos);
        Suffix := Copy(Node.Text, LocalPos + 1, MaxInt);
        Node.Text := Prefix;
        Nodes.Insert(I + 1, MakeTextNode(Text));
        if Suffix <> '' then
          Nodes.Insert(I + 2, MakeTextNode(Suffix));
        Exit;
      end
      else if Node.Tag = 'image' then
      begin
        Nodes.Insert(I + 1, MakeTextNode(Text));
        Exit;
      end
      else
      begin
        InlineInsertText(Node.Children, Pos - NodeStart, Text);
        Exit;
      end;
    end;
    Offset := NodeEnd;
    Inc(I);
  end;
  Nodes.Add(MakeTextNode(Text));
end;

procedure InlineDeleteRange(Nodes: TFb2ObjectList; Pos, Len: Integer);
var
  I, Offset, NodeStart, NodeEnd, NodeLen, LocalPos, LocalEnd, DelEnd: Integer;
  Node: TStyleNode;
begin
  if (Nodes = nil) or (Len <= 0) then
    Exit;
  if Pos < 0 then
    Pos := 0;
  DelEnd := Pos + Len;
  Offset := 0;
  I := 0;
  while I < Nodes.Count do
  begin
    if not (Nodes[I] is TStyleNode) then
    begin
      Inc(I);
      Continue;
    end;
    Node := TStyleNode(Nodes[I]);
    NodeLen := NodeLength(Node);
    NodeStart := Offset;
    NodeEnd := Offset + NodeLen;
    if NodeLen = 0 then
    begin
      Inc(I);
      Continue;
    end;
    if NodeEnd <= Pos then
    begin
      Offset := NodeEnd;
      Inc(I);
      Continue;
    end;
    if NodeStart >= DelEnd then
      Break;

    if (NodeStart >= Pos) and (NodeEnd <= DelEnd) then
    begin
      Nodes.Delete(I);
      Offset := NodeEnd;
      Continue;
    end;

    if Node.Tag = TEXT_NODE_NAME then
    begin
      LocalPos := 0;
      if Pos > NodeStart then
        LocalPos := Pos - NodeStart;
      LocalEnd := DelEnd - NodeStart;
      if LocalEnd > NodeLen then
        LocalEnd := NodeLen;
      Node.Text := Copy(Node.Text, 1, LocalPos) +
        Copy(Node.Text, LocalEnd + 1, MaxInt);
      if Node.Text = '' then
        Nodes.Delete(I)
      else
        Inc(I);
      Offset := NodeEnd;
      Continue;
    end;

    if Node.Tag = 'image' then
    begin
      { Длина 1 — целая картинка попадает в диапазон целиком и удаляется выше. }
      Inc(I);
      Offset := NodeEnd;
      Continue;
    end;

    { Стилевой узел: частичное пересечение — рекурсивно. }
    LocalPos := 0;
    if Pos > NodeStart then
      LocalPos := Pos - NodeStart;
    LocalEnd := DelEnd - NodeStart;
    if LocalEnd > NodeLen then
      LocalEnd := NodeLen;
    if LocalEnd > LocalPos then
      InlineDeleteRange(Node.Children, LocalPos, LocalEnd - LocalPos);
    if (Node.Children = nil) or (Node.Children.Count = 0) then
      Nodes.Delete(I)
    else
      Inc(I);
    Offset := NodeEnd;
  end;
end;

function TryReplaceInTextNode(Nodes: TFb2ObjectList; Pos, DelLen: Integer;
  const Text: UnicodeString): Boolean;
var
  I, Offset, NodeLen, NodeStart, NodeEnd, LocalStart, LocalEnd: Integer;
  Node: TStyleNode;
begin
  Result := False;
  if Nodes = nil then
    Exit;
  Offset := 0;
  for I := 0 to Nodes.Count - 1 do
  begin
    if not (Nodes[I] is TStyleNode) then
      Continue;
    Node := TStyleNode(Nodes[I]);
    NodeLen := NodeLength(Node);
    NodeStart := Offset;
    NodeEnd := Offset + NodeLen;
    if NodeLen = 0 then
      Continue;
    if (NodeStart <= Pos) and (Pos + DelLen <= NodeEnd) then
    begin
      if Node.Tag = TEXT_NODE_NAME then
      begin
        LocalStart := Pos - NodeStart;
        LocalEnd := Pos + DelLen - NodeStart;
        Node.Text := Copy(Node.Text, 1, LocalStart) + Text +
          Copy(Node.Text, LocalEnd + 1, MaxInt);
        Result := True;
        Exit;
      end;
      if Node.Tag = 'image' then
        Exit(False);
      { Диапазон внутри стилевого узла (в т. ч. совпадает с его границами) —
        пробуем заменить в одном текстовом узле, чтобы стиль сохранился. }
      if TryReplaceInTextNode(Node.Children, Pos - NodeStart, DelLen,
        Text) then
      begin
        Result := True;
        Exit;
      end;
      Exit(False);
    end;
    Offset := NodeEnd;
  end;
end;

procedure InlineReplaceRange(Nodes: TFb2ObjectList; Pos, DelLen: Integer;
  const Text: UnicodeString);
begin
  if (Nodes = nil) or (Pos < 0) then
    Exit;
  if (DelLen > 0) and (Text <> '') and
     TryReplaceInTextNode(Nodes, Pos, DelLen, Text) then
    Exit;
  if DelLen > 0 then
    InlineDeleteRange(Nodes, Pos, DelLen);
  if Text <> '' then
    InlineInsertText(Nodes, Pos, Text);
end;

procedure InlineSetText(Nodes: TFb2ObjectList; const NewText: UnicodeString);
var
  Old: UnicodeString;
  P, S: Integer;
begin
  if Nodes = nil then
    Exit;
  Old := InlineText(Nodes);
  if Old = NewText then
    Exit;
  P := 0;
  while (P < Length(Old)) and (P < Length(NewText)) and
    (Old[P + 1] = NewText[P + 1]) do
    Inc(P);
  S := 0;
  while (S < Length(Old) - P) and (S < Length(NewText) - P) and
    (Old[Length(Old) - S] = NewText[Length(NewText) - S]) do
    Inc(S);
  InlineReplaceRange(Nodes, P, Length(Old) - P - S,
    Copy(NewText, P + 1, Length(NewText) - P - S));
end;

{ ===================== Стили по диапазону ===================== }

procedure MoveAll(Src, Dst: TFb2ObjectList);
begin
  while Src.Count > 0 do
    Dst.Add(Src.Extract(Src.Items[0]));
end;

function NewStyleNodeLike(Src: TStyleNode): TStyleNode;
begin
  Result := TStyleNode.Create(Src.Tag);
  Result.StyleName := Src.StyleName;
  Result.Href := Src.Href;
  Result.LinkType := Src.LinkType;
  Result.ImageHref := Src.ImageHref;
  Result.ImageAlt := Src.ImageAlt;
  Result.Lang := Src.Lang;
  Result.XlinkType := Src.XlinkType;
end;

{ Разделить список Src на Left (символы [0, Pos)) и Right ([Pos, конец)).
  Стилевые узлы на границе разрезаются на два с теми же атрибутами. Src
  опустошается (объекты переносятся). }
procedure SplitNodes(Src, Left, Right: TFb2ObjectList; Pos: Integer);
var
  Offset, NodeLen, NodeStart, NodeEnd, LocalPos: Integer;
  Node, SN, LeftStyle, RightStyle: TStyleNode;
  LeftInner, RightInner: TFb2ObjectList;
begin
  if Src = nil then
    Exit;
  Offset := 0;
  while Src.Count > 0 do
  begin
    Node := TStyleNode(Src.Extract(Src.Items[0]));
    NodeLen := NodeLength(Node);
    NodeStart := Offset;
    NodeEnd := Offset + NodeLen;
    if NodeEnd <= Pos then
    begin
      Left.Add(Node);
      Offset := NodeEnd;
      Continue;
    end;
    if NodeStart >= Pos then
    begin
      Right.Add(Node);
      Offset := NodeEnd;
      Continue;
    end;
    if Node.Tag = TEXT_NODE_NAME then
    begin
      LocalPos := Pos - NodeStart;
      SN := TStyleNode.Create(TEXT_NODE_NAME, Copy(Node.Text, 1, LocalPos));
      Left.Add(SN);
      SN := TStyleNode.Create(TEXT_NODE_NAME,
        Copy(Node.Text, LocalPos + 1, MaxInt));
      Right.Add(SN);
      Node.Free;
    end
    else if Node.Tag = 'image' then
    begin
      Right.Add(Node);
    end
    else
    begin
      LeftInner := TFb2ObjectList.Create;
      RightInner := TFb2ObjectList.Create;
      try
        SplitNodes(Node.Children, LeftInner, RightInner, Pos - NodeStart);
        if LeftInner.Count > 0 then
        begin
          LeftStyle := NewStyleNodeLike(Node);
          MoveAll(LeftInner, LeftStyle.Children);
          Left.Add(LeftStyle);
        end;
        if RightInner.Count > 0 then
        begin
          RightStyle := NewStyleNodeLike(Node);
          MoveAll(RightInner, RightStyle.Children);
          Right.Add(RightStyle);
        end;
      finally
        LeftInner.Free;
        RightInner.Free;
      end;
      Node.Free;
    end;
    Offset := NodeEnd;
  end;
end;

procedure InlineApplyStyle(Nodes: TFb2ObjectList; Pos, Len: Integer;
  const ATag: UnicodeString; const AStyleName: UnicodeString = '';
  const AHref: UnicodeString = ''; const ALinkType: UnicodeString = '';
  const AXlinkType: UnicodeString = ''; const ALang: UnicodeString = '');
var
  A, Rest, B, C: TFb2ObjectList;
  Styled: TStyleNode;
begin
  if (Nodes = nil) or (Len <= 0) or (ATag = '') then
    Exit;
  if Pos < 0 then
    Pos := 0;
  A := TFb2ObjectList.Create;
  Rest := TFb2ObjectList.Create;
  B := TFb2ObjectList.Create;
  C := TFb2ObjectList.Create;
  try
    SplitNodes(Nodes, A, Rest, Pos);
    SplitNodes(Rest, B, C, Len);
    MoveAll(A, Nodes);
    if B.Count > 0 then
    begin
      Styled := TStyleNode.Create(ATag);
      Styled.StyleName := AStyleName;
      Styled.Href := AHref;
      Styled.LinkType := ALinkType;
      Styled.XlinkType := AXlinkType;
      Styled.Lang := ALang;
      MoveAll(B, Styled.Children);
      Nodes.Add(Styled);
    end;
    MoveAll(C, Nodes);
  finally
    A.Free;
    Rest.Free;
    B.Free;
    C.Free;
  end;
end;

procedure FlattenTag(Nodes: TFb2ObjectList; const Tag, StyleName: UnicodeString);
var
  I: Integer;
  Node: TStyleNode;
  Match: Boolean;
begin
  if Nodes = nil then
    Exit;
  I := 0;
  while I < Nodes.Count do
  begin
    if not (Nodes[I] is TStyleNode) then
    begin
      Inc(I);
      Continue;
    end;
    Node := TStyleNode(Nodes[I]);
    if (Node.Tag = TEXT_NODE_NAME) or (Node.Tag = 'image') then
    begin
      Inc(I);
      Continue;
    end;
    Match := (Node.Tag = Tag) and
      ((StyleName = '') or (Node.StyleName = StyleName));
    if Match then
    begin
      Nodes.Extract(Node);
      while (Node.Children <> nil) and (Node.Children.Count > 0) do
      begin
        Nodes.Insert(I, Node.Children.Extract(Node.Children.Items[0]));
        Inc(I);
      end;
      Node.Free;
      { Не увеличиваем I: вставленные дети могли сами содержать тот же тег. }
      Continue;
    end;
    FlattenTag(Node.Children, Tag, StyleName);
    Inc(I);
  end;
end;

procedure InlineRemoveStyle(Nodes: TFb2ObjectList; Pos, Len: Integer;
  const ATag: UnicodeString; const AStyleName: UnicodeString = '');
var
  A, Rest, B, C: TFb2ObjectList;
begin
  if (Nodes = nil) or (Len <= 0) or (ATag = '') then
    Exit;
  if Pos < 0 then
    Pos := 0;
  A := TFb2ObjectList.Create;
  Rest := TFb2ObjectList.Create;
  B := TFb2ObjectList.Create;
  C := TFb2ObjectList.Create;
  try
    SplitNodes(Nodes, A, Rest, Pos);
    SplitNodes(Rest, B, C, Len);
    FlattenTag(B, ATag, AStyleName);
    MoveAll(A, Nodes);
    MoveAll(B, Nodes);
    MoveAll(C, Nodes);
  finally
    A.Free;
    Rest.Free;
    B.Free;
    C.Free;
  end;
end;

end.



